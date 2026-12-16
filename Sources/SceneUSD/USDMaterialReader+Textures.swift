import SceneCore
import SceneFormats

extension USDMaterialReader {
    enum TextureSlot {
        case diffuse, unlit, emission, normal, occlusion
        /// Metallic in blue and roughness in green of one texture, as glTF packs them.
        case metallicRoughness
        /// Separate single-channel textures, read from red.
        case metallic, roughness
    }

    /// Reads supported UV0 graphs from package members or an explicit standalone resolver.
    func texture(_ surface: USDPrim, slot: TextureSlot, opacity: Float = 1) throws(SceneFormatError)
        -> (property: MaterialProperty, factor: SIMD4<Float>, usesAlpha: Bool) {
        let input: String
        switch slot {
        case .diffuse: input = "inputs:diffuseColor.connect"
        case .emission, .unlit: input = "inputs:emissiveColor.connect"
        case .metallicRoughness, .metallic: input = "inputs:metallic.connect"
        case .roughness: input = "inputs:roughness.connect"
        case .normal: input = "inputs:normal.connect"
        case .occlusion: input = "inputs:occlusion.connect"
        }
        guard let colorConnection = try USDRead.attribute(surface, input, types: [[.metallicRoughness, .metallic, .roughness, .occlusion].contains(slot) ? "float" : (slot == .normal ? "normal3f" : "color3f")]) else {
            throw USDRead.invalid("Missing USD color texture connection")
        }
        let path = try target(colorConnection)
        let suffix = slot == .metallicRoughness ? ".outputs:b"
            : ([.occlusion, .metallic, .roughness].contains(slot) ? ".outputs:r" : ".outputs:rgb")
        guard path.hasSuffix(suffix) else { throw .unsupported("Unsupported USD texture output channel") }
        let texturePath = String(path.dropLast(suffix.count))
        if slot == .metallicRoughness {
            guard let roughness = try USDRead.attribute(surface, "inputs:roughness.connect", types: ["float"]),
                  try target(roughness) == texturePath + ".outputs:g" else {
                throw .unsupported("USD roughness must use the shared metallic texture green channel")
            }
        }
        let texture = try activePrim(at: texturePath, type: "Shader")
        guard try USDRead.attribute(texture, "info:id", types: ["token"]) == .string("UsdUVTexture") else {
            throw .unsupported("USD color source must be UsdUVTexture")
        }
        let allowed: Set<String> = ["info:id", "inputs:file", "inputs:st.connect", "inputs:sourceColorSpace", "inputs:fallback",
            "inputs:wrapS", "inputs:wrapT", "inputs:scale", "inputs:bias", "outputs:rgb", "outputs:a", "outputs:g", "outputs:b", "outputs:r", "colorSpace:name"]
        // Unauthored filters are UsdUVTexture's default, linear without mipmapping.
        var sampler = TextureSampler()
        switch try USDRead.attribute(texture, "inputs:magFilter", types: ["token"]).map(USDRead.string) ?? "linear" {
        case "nearest": sampler.magnificationFilter = .nearest
        case "linear": sampler.magnificationFilter = .linear
        default: throw .unsupported("USD texture filter inputs:magFilter")
        }
        switch try USDRead.attribute(texture, "inputs:minFilter", types: ["token"]).map(USDRead.string) ?? "linear" {
        case "nearest": (sampler.minificationFilter, sampler.mipFilter) = (.nearest, .none)
        case "linear": (sampler.minificationFilter, sampler.mipFilter) = (.linear, .none)
        case "nearestMipmapNearest": (sampler.minificationFilter, sampler.mipFilter) = (.nearest, .nearest)
        case "nearestMipmapLinear": (sampler.minificationFilter, sampler.mipFilter) = (.nearest, .linear)
        case "linearMipmapNearest": (sampler.minificationFilter, sampler.mipFilter) = (.linear, .nearest)
        case "linearMipmapLinear": (sampler.minificationFilter, sampler.mipFilter) = (.linear, .linear)
        default: throw .unsupported("USD texture filter inputs:minFilter")
        }
        guard texture.properties.allSatisfy({ allowed.contains($0.name) || $0.name == "inputs:minFilter" || $0.name == "inputs:magFilter" }) else {
            throw .unsupported("USD texture graph has unsupported inputs")
        }
        let isDataSlot = [.metallicRoughness, .metallic, .roughness, .normal, .occlusion].contains(slot)
        let colorSpaceAPI = try Self.colorSpaceAPI(texture)
        let authoredColorSpace = try USDRead.attribute(texture, "inputs:sourceColorSpace", types: ["token"])
            .map(USDRead.string) ?? colorSpaceAPI ?? "auto"
        // Color spaces beyond these (OpenColorIO names) read as `auto` unless strict.
        guard ["auto", "raw", "sRGB"].contains(authoredColorSpace) || !strict else { throw USDRead.invalid("Invalid USD source color space") }
        let colorSpace = ["auto", "raw", "sRGB"].contains(authoredColorSpace) ? authoredColorSpace : "auto"
        let biasValues: [Float]
        if let bias = try USDRead.attribute(texture, "inputs:bias", types: ["float4"]) {
            biasValues = try USDRead.tuple(bias, count: 4)
        } else { biasValues = [0,0,0,0] }
        if slot != .normal, slot != .occlusion, biasValues != [0,0,0,0] { throw .unsupported("USD texture bias") }
        let scaleValues: [Float]
        if let scale = try USDRead.attribute(texture, "inputs:scale", types: ["float4"]) {
            scaleValues = try USDRead.tuple(scale, count: 4)
        } else { scaleValues = [1,1,1,1] }
        let normalStrength: Float
        if slot == .normal {
            normalStrength = scaleValues[0] / 2
            // The normal input reads outputs:rgb, so alpha's scale and bias have no effect.
            guard normalStrength >= 0, abs(scaleValues[1]) == scaleValues[0], scaleValues[2] == 2,
                  Array(biasValues.prefix(3)) == [-normalStrength, -scaleValues[1] / 2, -1] else {
                throw .unsupported("USD normal map requires signed RGB decoding with uniform XY strength")
            }
        } else {
            normalStrength = 1
            guard scaleValues.prefix(3).allSatisfy({ $0 >= 0 && (slot == .emission || $0 <= 1) }),
                  (0...1).contains(scaleValues[3]) else { throw USDRead.invalid("USD texture scale outside supported range") }
        }
        if slot == .occlusion {
            guard scaleValues[1...3].allSatisfy({ $0 == 1 }),
                  biasValues == [1 - scaleValues[0], 0, 0, 0] else {
                throw .unsupported("USD occlusion requires red-channel strength scale and complementary bias")
            }
        }
        guard let st = try USDRead.attribute(texture, "inputs:st.connect", types: ["float2"]) else {
            throw .unsupported("USD texture requires UV primvar connection")
        }
        let uvPath = try target(st)
        guard uvPath.hasSuffix(".outputs:result") else { throw .unsupported("USD texture coordinate output") }
        var reader = try activePrim(at: String(uvPath.dropLast(".outputs:result".count)), type: "Shader")
        var uvTransform = Matrix4x4.identity
        if try USDRead.attribute(reader, "info:id", types: ["token"]) == .string("UsdTransform2d") {
            let allowed: Set<String> = ["info:id", "inputs:in.connect", "inputs:scale", "inputs:translation", "inputs:rotation", "outputs:result"]
            guard reader.properties.allSatisfy({ allowed.contains($0.name) }),
                  try USDRead.scalar(USDRead.attribute(reader, "inputs:rotation", types: ["float"]) ?? .number("0")) == 0 else {
                throw .unsupported("USD texture rotation or transform graph")
            }
            let scale = try USDRead.tuple(USDRead.attribute(reader, "inputs:scale", types: ["float2"]) ??
                .tuple([.number("1"), .number("1")]), count: 2)
            let translation = try USDRead.tuple(USDRead.attribute(reader, "inputs:translation", types: ["float2"]) ??
                .tuple([.number("0"), .number("0")]), count: 2)
            uvTransform[row: 0, column: 0] = scale[0]; uvTransform[row: 1, column: 1] = scale[1]
            uvTransform[row: 0, column: 3] = translation[0]; uvTransform[row: 1, column: 3] = 1 - scale[1] - translation[1]
            guard uvTransform.columnMajorElements.allSatisfy(\.isFinite),
                  let input = try USDRead.attribute(reader, "inputs:in.connect", types: ["float2"]) else {
                throw USDRead.invalid("Invalid USD UV transform input")
            }
            let path = try target(input)
            guard path.hasSuffix(".outputs:result") else { throw .unsupported("USD UV transform source") }
            reader = try activePrim(at: String(path.dropLast(".outputs:result".count)), type: "Shader")
        }
        guard try USDRead.attribute(reader, "info:id", types: ["token"]) == .string("UsdPrimvarReader_float2"),
              try USDRead.attribute(reader, "inputs:varname", types: ["string", "token"]) == .string("st"),
              reader.properties.allSatisfy({ ["info:id", "inputs:varname", "inputs:fallback", "outputs:result"].contains($0.name) }) else {
            throw .unsupported("USD texture requires a direct st primvar reader")
        }
        let alphaConnection = (slot != .diffuse && slot != .unlit) ? nil : try USDRead.attribute(surface, "inputs:opacity.connect", types: ["float"])
        if let alphaConnection, try target(alphaConnection) != texturePath + ".outputs:a" {
            throw .unsupported("USD opacity must use the diffuse texture alpha")
        }
        guard let file = try USDRead.attribute(texture, "inputs:file", types: ["asset"]), case .asset(let assetPath) = file else {
            throw .unsupported("USD texture without a file")
        }
        let bytes: [UInt8]
        if let archive, let layer = archive.defaultLayer {
            let entryPath = try packagePath(assetPath, relativeTo: layer.path)
            guard let entry = archive[entryPath] else { throw USDRead.invalid("Missing USDZ texture \(entryPath)") }
            bytes = Array(entry.data)
        } else {
            guard let resourceLoader else { throw .unsupported("Standalone USD textures require a resource loader") }
            guard !assetPath.isEmpty, !assetPath.hasPrefix("/"), !assetPath.contains(":"),
                  !assetPath.contains("\\"), !assetPath.contains("["), !assetPath.contains("]") else {
                throw .unsupported("USD external texture requires a relative file path")
            }
            // USD asset paths are literal paths, whereas SceneResourceLoader consumes URI references.
            let uri = assetPath.percentEncoded(allowing: .unreservedAndSlash)
            do { bytes = try resourceLoader(uri) }
            catch let error as SceneFormatError { throw error }
            catch { throw USDRead.invalid("Cannot load USD texture \(assetPath): \(error)") }
        }
        // "auto" is sRGB for 8-bit images with three or four channels and linear otherwise, as OpenUSD resolves it.
        let resolvedColorSpace = colorSpace == "auto" ? (Self.isEightBitColor(bytes) ? "sRGB" : "raw") : colorSpace
        guard !strict || resolvedColorSpace == (isDataSlot ? "raw" : "sRGB") else {
            throw .unsupported("USD color textures require sRGB and data textures require raw color space")
        }
        var image = try TextureImageLoader.decodeImage(bytes)
        // Constant opacity is independent of image alpha. Clear it before ordinary material blending.
        if slot == .diffuse || slot == .unlit, alphaConnection == nil {
            for y in 0..<image.height {
                for x in 0..<image.width { image.pixels[y * image.bytesPerRow + x * 4 + 3] = 255 }
            }
        }
        if slot == .normal, scaleValues[1] < 0 {
            // Standard USD normals, like glTF's and the engine's, have +Y toward the image's top. A negative Y
            // scale decodes the opposite convention, so invert green to restore the standard one.
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let offset = y * image.bytesPerRow + x * 4 + 1
                    image.pixels[offset] = 255 - image.pixels[offset]
                }
            }
        }
        var property = MaterialProperty.texture(.image(image))
        property.contentsTransform = uvTransform
        if slot == .normal { property.intensity = normalStrength }
        if slot == .occlusion { property.intensity = scaleValues[0] }
        property.sampler = sampler
        property.sampler.wrapS = try wrap(texture, name: "inputs:wrapS")
        property.sampler.wrapT = try wrap(texture, name: "inputs:wrapT")
        return (property, SIMD4(scaleValues[0], scaleValues[1], scaleValues[2], alphaConnection == nil ? opacity : scaleValues[3]), alphaConnection != nil)
    }

    /// The source colour space a texture's own `ColorSpaceAPI` names, as `inputs:sourceColorSpace` would, for when
    /// that isn't authored: Blender 4.2 and later write the API (`srgb_rec709_display` for colour, `data` for data)
    /// in place of the input. Nil when unnamed or the name is neither sRGB nor linear data.
    static func colorSpaceAPI(_ texture: USDPrim) throws(SceneFormatError) -> String? {
        guard let value = try USDRead.attribute(texture, "colorSpace:name", types: ["token"]) else { return nil }
        let name = try USDRead.string(value).lowercased()
        if name.hasPrefix("srgb_") || name == "srgb" { return "sRGB" }
        if ["raw", "data", "identity"].contains(name) { return "raw" }
        return nil
    }

    /// Whether an image is 8 bits per channel with three or four channels. PNG headers say; JPEG files are
    /// assumed to be colour, since grayscale JPEG is not distinguished from colour here.
    private static func isEightBitColor(_ bytes: [UInt8]) -> Bool {
        guard PNGDecoder.isPNG(bytes) else { return true }
        // IHDR: bit depth at byte 24, colour type at 25 (2 RGB, 3 palette, 6 RGBA; 0 and 4 are grayscale).
        guard bytes.count > 25 else { return false }
        return bytes[24] == 8 && [2, 3, 6].contains(bytes[25])
    }

    /// Packs separate metallic and roughness textures into one image, metallic in blue and roughness in green,
    /// the layout the material descriptor shares between its metalness and roughness properties.
    func packMetallicRoughness(metallic: MaterialProperty, roughness: MaterialProperty) throws(SceneFormatError) -> MaterialProperty {
        guard case .texture(.image(let metal)) = metallic.contents, case .texture(.image(let rough)) = roughness.contents,
              metal.width == rough.width, metal.height == rough.height else {
            throw .unsupported("USD metallic and roughness textures must have the same size")
        }
        guard metallic.sampler == roughness.sampler, metallic.contentsTransform == roughness.contentsTransform,
              metallic.mappingChannel == roughness.mappingChannel else {
            throw .unsupported("USD metallic and roughness textures must share sampling and coordinates")
        }
        var pixels = [UInt8](repeating: 0, count: metal.width * metal.height * 4)
        for y in 0..<metal.height {
            for x in 0..<metal.width {
                let target = (y * metal.width + x) * 4
                pixels[target + 1] = rough.pixels[y * rough.bytesPerRow + x * 4]
                pixels[target + 2] = metal.pixels[y * metal.bytesPerRow + x * 4]
                pixels[target + 3] = 255
            }
        }
        var packed = metallic
        packed.contents = .texture(.image(ImageBuffer(width: metal.width, height: metal.height, format: .rgba8, pixels: pixels)))
        return packed
    }

    private func wrap(_ texture: USDPrim, name: String) throws(SceneFormatError) -> TextureWrapMode {
        let value = try USDRead.attribute(texture, name, types: ["token"]) ?? .string("black")
        switch try USDRead.string(value) {
        case "clamp": return .clamp
        case "repeat": return .repeat
        case "mirror": return .mirror
        case "black": return .clampToBorder
        default: throw .unsupported("USD texture metadata wrapping")
        }
    }

    private func packagePath(_ asset: String, relativeTo layer: String) throws(SceneFormatError) -> String {
        guard !asset.isEmpty, !asset.hasPrefix("/"), !asset.contains(":"), !asset.contains("\\"),
              !asset.contains("["), !asset.contains("]") else {
            throw .unsupported("USD texture must be a relative package member")
        }
        var components = layer.split(separator: "/").dropLast().map(String.init)
        for component in asset.split(separator: "/", omittingEmptySubsequences: false) {
            if component == "." { continue }
            if component == ".." {
                guard !components.isEmpty else { throw USDRead.invalid("USD texture escapes package") }
                components.removeLast()
            } else {
                guard !component.isEmpty else { throw USDRead.invalid("Empty USD texture path component") }
                components.append(String(component))
            }
        }
        return components.joined(separator: "/")
    }
}

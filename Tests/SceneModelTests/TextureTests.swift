import Foundation
import SceneModel
import Testing

/// Textures against Model I/O's, from the `textures` family of reference data.
@Suite struct TextureTests {

    static let reference = Result { try DataModelReference.named("textures") }

    static func bytes(_ label: String) throws -> [UInt8] { try reference.get().values(label).map { UInt8($0) } }

    /// The description the oracle records: width, height, row stride, channels, encoding and mip levels.
    static func expectDescription(_ texture: ModelTexture, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let reference = try reference.get()
        let theirs = try reference.values(label)
        let ours = [Double(texture.dimensions.x), Double(texture.dimensions.y), Double(texture.rowStride),
                    Double(texture.channelCount), Double(texture.channelEncoding?.rawValue ?? 0), Double(texture.mipLevelCount)]
        #expect(ours == theirs, "\(label)", sourceLocation: sourceLocation)
        #expect(texture.isCube == (try reference.flag(label + ".isCube")), "\(label) isCube", sourceLocation: sourceLocation)
        #expect(texture.hasAlphaValues == (try reference.flag(label + ".hasAlphaValues")), "\(label) hasAlphaValues",
                sourceLocation: sourceLocation)
    }

    /// Texels from both origins, each channel within `tolerance`.
    static func expectTexels(_ texture: ModelTexture, _ label: String, tolerance: Int = 0,
                             sourceLocation: SourceLocation = #_sourceLocation) throws {
        for origin in ["topLeft", "bottomLeft"] {
            let theirs = try bytes(label + "." + origin)
            let ours = (origin == "topLeft" ? texture.texelDataWithTopLeftOrigin() : texture.texelDataWithBottomLeftOrigin()) ?? []
            let worst = zip(ours, theirs).map { abs(Int($0) - Int($1)) }.max() ?? 0
            #expect(ours.count == theirs.count && worst <= tolerance, "\(label) \(origin): worst \(worst)",
                    sourceLocation: sourceLocation)
        }
    }

    // MARK: Textures of data

    @Test func encodingsAreModelIOs() throws {
        let encodings: [TextureChannelEncoding] = [.uInt8, .uInt16, .uInt24, .uInt32, .float16, .float16SR, .float32]
        #expect(encodings.map { Double($0.rawValue) } == (try Self.reference.get().values("encodings")))
    }

    @Test func anEmptyTextureHasNothing() throws {
        let texture = ModelTexture()
        try Self.expectDescription(texture, "empty")
        #expect(texture.texelDataWithTopLeftOrigin() == nil)
    }

    @Test func dataKeepsItsOriginAndAlpha() throws {
        let raw = (0..<24).map { UInt8($0 * 10) }
        for top in [true, false] {
            let texture = ModelTexture(data: raw, topLeftOrigin: top, name: "raw", dimensions: SIMD2(3, 2), rowStride: 12,
                                       channelCount: 4, channelEncoding: .uInt8, isCube: false)
            try Self.expectDescription(texture, "data.\(top ? "topLeft" : "bottomLeft")")
            try Self.expectTexels(texture, "data.\(top ? "topLeft" : "bottomLeft")")
        }
        let opaque = ModelTexture(data: [UInt8](repeating: 255, count: 16), topLeftOrigin: true, name: "opaque",
                                  dimensions: SIMD2(2, 2), rowStride: 8, channelCount: 4, channelEncoding: .uInt8, isCube: false)
        try Self.expectDescription(opaque, "data.opaque")
        let rgb = ModelTexture(data: (0..<12).map { UInt8($0 * 20) }, topLeftOrigin: true, name: "rgb", dimensions: SIMD2(2, 2),
                               rowStride: 6, channelCount: 3, channelEncoding: .uInt8, isCube: false)
        try Self.expectDescription(rgb, "data.rgb")
        try Self.expectTexels(rgb, "data.rgb")
    }

    @Test(arguments: [(8, 8), (5, 4), (7, 3), (3, 7), (6, 5), (16, 4)])
    func mipLevelsAreMadeAsModelIOMakesThem(_ size: (Int, Int)) throws {
        let (width, height) = size
        var texels: [UInt8] = []
        for index in 0..<(width * height) { texels += [UInt8(index & 255), UInt8(index >> 8), 0, 255] }
        let texture = ModelTexture(data: texels, topLeftOrigin: true, name: "mips", dimensions: SIMD2(Int32(width), Int32(height)),
                                   rowStride: width * 4, channelCount: 4, channelEncoding: .uInt8, isCube: false)
        let label = "mips.\(width)x\(height)"
        let reference = try Self.reference.get()
        #expect(Double(texture.mipLevelCount) == (try reference.value(label + ".before")))
        for level in 1...4 {
            #expect(texture.texelDataWithTopLeftOrigin(atMipLevel: level, create: true) == (try Self.bytes(label + ".\(level)")),
                    "\(label) level \(level)")
            #expect(Double(texture.mipLevelCount) == (try reference.value(label + ".\(level).count")))
        }
        #expect(texture.texelDataWithTopLeftOrigin(atMipLevel: 6, create: false) == nil)
    }

    @Test func otherLayoutsGetEmptyMipLevels() throws {
        let gray = ModelTexture(data: (0..<16).map { UInt8($0 * 10) }, topLeftOrigin: true, name: "gray", dimensions: SIMD2(4, 4),
                                rowStride: 4, channelCount: 1, channelEncoding: .uInt8, isCube: false)
        #expect(gray.texelDataWithTopLeftOrigin(atMipLevel: 1, create: true) == (try Self.bytes("mips.gray.1")))
    }

    @Test func cubesFlipWholeAndMipFaceByFace() throws {
        let cube = ModelTexture(data: (0..<24).flatMap { [UInt8($0), 0, 0, 255] }, topLeftOrigin: true, name: "cube",
                                dimensions: SIMD2(2, 12), rowStride: 8, channelCount: 4, channelEncoding: .uInt8, isCube: true)
        try Self.expectDescription(cube, "cube")
        try Self.expectTexels(cube, "cube")
        #expect(cube.texelDataWithTopLeftOrigin(atMipLevel: 1, create: true) == (try Self.bytes("cube.1")))
    }

    // MARK: Image files

    /// JPEG decoders round differently; ours is within 3 of ImageIO on the fixture.
    @Test(arguments: ["rgba.png", "rgb.png", "gray.png", "height.png", "photo.jpg"])
    func imageFilesReadBottomUpAndPremultiplied(_ file: String) throws {
        let texture = ModelURLTexture(url: try AssetImportTests.fixture(file), name: "image")
        let tolerance = file.hasSuffix(".jpg") ? 3 : 0
        try Self.expectDescription(texture, "url.\(file)")
        try Self.expectTexels(texture, "url.\(file)", tolerance: tolerance)
        let mip = texture.texelDataWithTopLeftOrigin(atMipLevel: 1, create: true) ?? []
        let theirs = try Self.bytes("url.\(file).1")
        #expect(mip.count == theirs.count && zip(mip, theirs).allSatisfy { abs(Int($0) - Int($1)) <= tolerance }, "\(file) level 1")
    }

    @Test func writtenFilesHoldColorsDividedByAlpha() throws {
        var translucent: [UInt8] = []
        for index in 0..<16 { translucent += [UInt8(index * 16), UInt8(255 - index * 8), UInt8(index * 5), [255, 128, 64, 0][index % 4]] }
        let written = ModelTexture(data: translucent, topLeftOrigin: true, name: "written", dimensions: SIMD2(4, 4), rowStride: 16,
                                   channelCount: 4, channelEncoding: .uInt8, isCube: false)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("scene-model-written-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(written.write(to: file) == (try Self.reference.get().flag("written.ok")))
        let read = ModelURLTexture(url: file, name: "written")
        try Self.expectDescription(read, "written")
        try Self.expectTexels(read, "written")
    }

    @Test func aMissingNameHasNoTexture() throws {
        #expect(ModelTexture.named("missing-texture") == nil)
        #expect((try Self.reference.get().string("named")) == "nil")
        let missing = ModelURLTexture(url: URL(fileURLWithPath: "/nonexistent/missing.png"), name: "missing")
        #expect(missing.dimensions == .zero && missing.texelDataWithTopLeftOrigin() == nil)
    }

    // MARK: Made textures

    @Test func checkerboardsStartWithTheSecondColor() throws {
        let red = SIMD4<Float>(1, 0, 0, 1), blue = SIMD4<Float>(0, 0, 1, 0.5)
        let small = ModelCheckerboardTexture(divisions: 2, name: "checker", dimensions: SIMD2(4, 4), channelCount: 4,
                                             channelEncoding: .uInt8, color1: red, color2: blue)
        try Self.expectDescription(small, "checkerboard.4x4")
        try Self.expectTexels(small, "checkerboard.4x4")
        let odd = ModelCheckerboardTexture(divisions: 3, name: "checker", dimensions: SIMD2(7, 5), channelCount: 4,
                                           channelEncoding: .uInt8, color1: SIMD4(0.25, 0.25, 0.25, 1), color2: SIMD4(0.2, 0.6, 0.9, 1))
        try Self.expectDescription(odd, "checkerboard.7x5")
        try Self.expectTexels(odd, "checkerboard.7x5")
    }

    @Test func colorGradientsRunThroughHue() throws {
        let red = SIMD4<Float>(1, 0, 0, 1), blue = SIMD4<Float>(0, 0, 1, 0.5)
        let cases: [(SIMD4<Float>, SIMD4<Float>, SIMD2<Int32>, String)] = [
            (red, blue, SIMD2(2, 5), "gradient.red.blue.2x5"),
            (SIMD4(0.5, 0.25, 0.1, 1), SIMD4(0.2, 0.4, 0.9, 0.5), SIMD2(1, 6), "gradient.brown.clear.1x6"),
            (blue, red, SIMD2(1, 4), "gradient.blue.red.1x4"),
        ]
        for (from, to, size, label) in cases {
            let swatch = ModelColorSwatchTexture(colorGradientFrom: from, to: to, name: "swatch", textureDimensions: size)
            try Self.expectDescription(swatch, label)
            // Model I/O's float rounding puts one channel a step lower.
            try Self.expectTexels(swatch, label, tolerance: 1)
        }
    }

    /// Model I/O's black-body colors come from a fit this doesn't reproduce: measured, the largest difference is 14
    /// steps, at 1000 K, and 5 from 1250 K up.
    @Test func temperatureGradientsAreBlackBodyColors() throws {
        let records = try Self.reference.get().values("temperatures")
        for at in stride(from: 0, to: records.count, by: 5) {
            let kelvin = Float(records[at])
            let swatch = ModelColorSwatchTexture(colorTemperatureGradientFrom: kelvin, toColorTemperature: kelvin, name: nil,
                                                 textureDimensions: SIMD2(1, 1))
            let ours = swatch.texelDataWithTopLeftOrigin() ?? []
            let worst = (0..<4).map { abs(Int(ours[$0]) - Int(records[at + 1 + $0])) }.max() ?? 0
            #expect(worst <= (kelvin < 1250 ? 14 : 5), "\(kelvin) K: \(ours) vs \(records[at + 1...at + 4])")
        }
        for (from, to, width, height) in [(2000, 9000, 2, 8), (9000, 2000, 1, 4), (1000, 16000, 3, 3), (4000, 4000, 1, 1)] {
            let label = "temperature.\(from).\(to).\(width)x\(height)"
            let swatch = ModelColorSwatchTexture(colorTemperatureGradientFrom: Float(from), toColorTemperature: Float(to), name: "swatch",
                                                 textureDimensions: SIMD2(Int32(width), Int32(height)))
            try Self.expectDescription(swatch, label)
            try Self.expectTexels(swatch, label, tolerance: 6)
        }
    }

    @Test func normalMapsAreCentralDifferences() throws {
        let height = ModelURLTexture(url: try AssetImportTests.fixture("height.png"), name: "height")
        for smoothness: Float in [0, 0.1] {
            for contrast: Float in [0.5, 1, 2] {
                let label = "normalMap.\(smoothness).\(contrast)"
                let map = ModelNormalMapTexture(byGeneratingNormalMapWith: height, name: "normals", smoothness: smoothness,
                                                contrast: contrast)
                try Self.expectDescription(map, label)
                try Self.expectTexels(map, label)
            }
        }
        // Heights from color are the channels' mean here; Model I/O's normals are within 19 steps of it.
        let colors = ModelURLTexture(url: try AssetImportTests.fixture("rgb.png"), name: "colors")
        try Self.expectTexels(ModelNormalMapTexture(byGeneratingNormalMapWith: colors, name: "normals", smoothness: 0, contrast: 1),
                              "normalMap.rgb", tolerance: 19)
    }

    /// Noise is the same kind as Model I/O's, not the same values: the description matches, the values repeat, and
    /// smoother noise changes less from texel to texel.
    @Test func noiseIsRepeatableAndSmoothnessSmooths() throws {
        func make(_ smoothness: Float) -> ModelNoiseTexture {
            ModelNoiseTexture(scalarNoiseWithSmoothness: smoothness, name: "noise", textureDimensions: SIMD2(16, 16), channelCount: 1,
                              channelEncoding: .uInt8, grayscale: true)
        }
        func roughness(_ texels: [UInt8]) -> Double {
            var total = 0
            for y in 0..<16 { for x in 0..<15 { total += abs(Int(texels[y * 16 + x + 1]) - Int(texels[y * 16 + x])) } }
            return Double(total) / (16 * 15)
        }
        var ours: [Double] = [], theirs: [Double] = []
        for smoothness: Float in [0, 0.5, 1] {
            let texture = make(smoothness)
            try Self.expectDescription(texture, "noise.scalar.\(smoothness)")
            let texels = try #require(texture.texelDataWithTopLeftOrigin())
            #expect(texels == make(smoothness).texelDataWithTopLeftOrigin())
            ours.append(roughness(texels))
            theirs.append(roughness(try Self.bytes("noise.scalar.\(smoothness).topLeft")))
        }
        #expect(ours[0] > ours[1] && ours[1] > ours[2], "ours \(ours)")
        #expect(theirs[0] > theirs[1] && theirs[1] > theirs[2], "theirs \(theirs)")
        let color = ModelNoiseTexture(scalarNoiseWithSmoothness: 0.5, name: "noise", textureDimensions: SIMD2(16, 16), channelCount: 4,
                                      channelEncoding: .uInt8, grayscale: false)
        try Self.expectDescription(color, "noise.scalar.color")
        let vector = ModelNoiseTexture(vectorNoiseWithSmoothness: 0.5, name: "noise", textureDimensions: SIMD2(16, 16), channelEncoding: .uInt8)
        try Self.expectDescription(vector, "noise.vector")
        for frequency: Float in [0.1, 0.3] {
            let cellular = ModelNoiseTexture(cellularNoiseWithFrequency: frequency, name: "noise", textureDimensions: SIMD2(16, 16),
                                             channelEncoding: .uInt8)
            try Self.expectDescription(cellular, "noise.cellular.\(frequency)")
            #expect(Set(cellular.texelDataWithTopLeftOrigin() ?? []).count > 8)
        }
    }

    /// The sky is Preetham's model, not Model I/O's Hosek–Wilkie, so its values differ; its layout, properties and
    /// the shape of its light match: the east and west faces mirror each other, the zenith face is the bluest, and the ground
    /// differs from the sky.
    @Test func skyCubesAreSixFacesOfSky() throws {
        for (label, turbidity, elevation, scattering, albedo) in [("clear", Float(0.5), Float(0.6), Float(0.3), Float(0.2)),
                                                                  ("hazy", 1, 0.2, 0.8, 0.5)] {
            let sky = ModelSkyCubeTexture(name: "sky", channelEncoding: .uInt8, textureDimensions: SIMD2(16, 16), turbidity: turbidity,
                                          sunElevation: elevation, upperAtmosphereScattering: scattering, groundAlbedo: albedo)
            try Self.expectDescription(sky, "sky.\(label)")
            let properties = try Self.reference.get().floats("sky.\(label).properties")
            let ours = [sky.turbidity, sky.sunElevation, sky.sunAzimuth, sky.upperAtmosphereScattering, sky.groundAlbedo,
                        sky.horizonElevation, sky.gamma, sky.exposure, sky.brightness, sky.contrast, sky.saturation,
                        sky.highDynamicRangeCompression.x, sky.highDynamicRangeCompression.y]
            #expect(close(ours, properties), "\(label) \(ours) vs \(properties)")
            for texels in [try #require(sky.texelDataWithTopLeftOrigin()), try Self.bytes("sky.\(label).topLeft")] {
                let face = 16 * 16 * 4
                func mean(_ index: Int, _ channel: Int) -> Double {
                    let values = stride(from: index * face + channel, to: (index + 1) * face, by: 4).map { Double(texels[$0]) }
                    return values.reduce(0, +) / Double(values.count)
                }
                // Each row of one is the other's backwards, to a step of rounding.
                let mirrored = (0..<16 * 16).allSatisfy { index in
                    let (y, x) = index.quotientAndRemainder(dividingBy: 16)
                    return (0..<3).allSatisfy { abs(Int(texels[index * 4 + $0]) - Int(texels[face + (y * 16 + 15 - x) * 4 + $0])) <= 1 }
                }
                #expect(mirrored, "\(label) east and west")
                let blueness = (0..<6).map { mean($0, 2) - mean($0, 0) }
                #expect(blueness.firstIndex(of: blueness.max()!) == 2, "\(label) \(blueness)")
                #expect(abs(mean(3, 0) - mean(2, 0)) > 10, "\(label) ground")
            }
        }
    }
}

/// Materials that name textures, from MTL and USD, before and after `loadTextures`, against Model I/O's.
@Suite struct MaterialTextureTests {

    @Test(arguments: ["textured.obj", "textured.usda", "textured.usdz"], [false, true])
    func materialsNameAndLoadTexturesAsModelIODoes(_ file: String, _ load: Bool) throws {
        let reference = try TextureTests.reference.get()
        let url = try AssetImportTests.fixture(file)
        let fixtures = url.deletingLastPathComponent().deletingLastPathComponent().path + "/"
        let asset = try ModelAsset(url: url)
        if load { asset.loadTextures() }
        let material = try #require(asset.childObjects(of: ModelMesh.self).first?.submeshes.first?.material)
        let label = "\(file).\(load ? "loaded" : "named").\(material.name)"
        let names = try reference.text(label + ".properties")
        #expect((0..<material.count).map { material[$0]!.name } == names, "\(label)")
        for (index, name) in names.enumerated() where index < material.count {
            let property = try #require(material[index])
            let at = "\(label).\(name)"
            let semanticAndType = try reference.values(at)
            #expect([Double(property.semantic.rawValue), Double(property.type.rawValue)] == semanticAndType, "\(at)")
            if property.type == .string {
                let theirs = try reference.string(at + ".string")
                #expect((property.stringValue ?? "nil").replacingOccurrences(of: fixtures, with: "<fixtures>/") == theirs, "\(at) path")
            }
            try expectSampler(property.textureSamplerValue, at + ".sampler", reference)
        }
    }

    func expectSampler(_ sampler: ModelTextureSampler?, _ label: String, _ reference: DataModelReference) throws {
        if reference.records.contains(where: { $0.label == label }) {
            #expect(sampler == nil, "\(label) should have no sampler")
            return
        }
        let sampler = try #require(sampler, "\(label)")
        if let filter = sampler.hardwareFilter {
            let ours = [filter.sWrapMode, filter.tWrapMode, filter.rWrapMode].map { Double($0.rawValue) }
                + [Double(filter.minFilter.rawValue), Double(filter.magFilter.rawValue), Double(filter.mipFilter.rawValue)]
            #expect(ours == (try reference.values(label + ".filter")), "\(label) filter")
        } else {
            #expect((try reference.string(label + ".filter")) == "nil", "\(label) filter")
        }
        let texture = label + ".texture"
        if let ours = sampler.texture {
            try TextureTests.expectDescription(ours, texture)
            try TextureTests.expectTexels(ours, texture)
            #expect(ours.name == (try reference.string(texture + ".name")))
        } else {
            #expect((try reference.string(texture)) == "nil", "\(texture)")
        }
    }
}

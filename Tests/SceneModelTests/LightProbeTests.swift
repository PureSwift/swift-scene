import Foundation
import SceneCore
import SceneModel
import Testing

/// Light probes, probe placement and photometric lights, against Model I/O's (`Fixtures/oracle/model-probes.json`).
@Suite struct LightProbeTests {
    static let reference = Result { try DataModelReference.named("probes") }

    /// A cube map 8 texels a side, as the oracle makes them.
    static func cube(_ side: Int = 8, _ texel: (Int, Int, Int) -> [UInt8]) -> ModelTexture {
        var data = [UInt8]()
        for face in 0..<6 { for y in 0..<side { for x in 0..<side { data += texel(face, x, y) } } }
        return ModelTexture(data: data, topLeftOrigin: true, name: "cube", dimensions: SIMD2(Int32(side), Int32(side * 6)),
                            rowStride: side * 4, channelCount: 4, channelEncoding: .uInt8, isCube: true)
    }

    /// Whether `a` matches `b` within `tolerance`, NaN matching NaN.
    static func matches(_ a: [Float], _ b: [Float], tolerance: Float = 1e-4) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { x, y in
            (x.isNaN && y.isNaN) || x == y || abs(x - y) <= tolerance * max(1, abs(y))
        }
    }

    // MARK: Spherical harmonics

    @Test func harmonicsOfAConstantCubeAreItsColorAlone() throws {
        let reference = try Self.reference.get()
        for level in 0...3 {
            let probe = LightProbe(reflectiveTexture: nil, irradianceTexture: Self.cube { _, _, _ in [255, 128, 64, 255] })
            probe.generateSphericalHarmonics(fromIrradiance: level)
            #expect(Double(probe.sphericalHarmonicsLevel) == (try reference.value("constant.\(level).level")))
            let ours = try #require(probe.sphericalHarmonicsCoefficients)
            #expect(Self.matches(ours, try reference.floats("constant.\(level).coefficients")), "level \(level): \(ours)")
        }
    }

    @Test(arguments: 0..<6)
    func harmonicsFollowModelIOsFaces(_ face: Int) throws {
        let probe = LightProbe(reflectiveTexture: nil, irradianceTexture: Self.cube { f, _, _ in f == face ? [255, 255, 255, 255] : [0, 0, 0, 255] })
        probe.generateSphericalHarmonics(fromIrradiance: 3)
        let ours = try #require(probe.sphericalHarmonicsCoefficients)
        #expect(Self.matches(ours, try Self.reference.get().floats("face.\(face).coefficients")), "\(ours)")
    }

    @Test func harmonicsFollowModelIOsTexelDirections() throws {
        let probe = LightProbe(reflectiveTexture: nil, irradianceTexture: Self.cube { face, x, y in
            face == 2 ? [UInt8(x * 32), UInt8(y * 32), 0, 255] : face == 4 ? [UInt8(y * 32), 0, UInt8(x * 32), 255] : [0, 0, 0, 255]
        })
        probe.generateSphericalHarmonics(fromIrradiance: 3)
        let ours = try #require(probe.sphericalHarmonicsCoefficients)
        #expect(Self.matches(ours, try Self.reference.get().floats("gradient.coefficients")), "\(ours)")
    }

    @Test func aProbeWithoutTexturesHasNoHarmonicsUntilAsked() throws {
        let reference = try Self.reference.get()
        let probe = LightProbe(reflectiveTexture: nil, irradianceTexture: nil)
        #expect([Double(probe.lightType.rawValue), Double(probe.sphericalHarmonicsLevel),
                 Double(probe.sphericalHarmonicsCoefficients?.count ?? 0)] == (try reference.values("bare")))
        probe.generateSphericalHarmonics(fromIrradiance: 2)
        #expect(Double(probe.sphericalHarmonicsLevel) == (try reference.value("bare.generated.level")))
        #expect(Self.matches(try #require(probe.sphericalHarmonicsCoefficients), try reference.floats("bare.generated.coefficients")))
    }

    /// Model I/O renders the irradiance on the GPU; this checks what it makes of a constant cube, whose red is
    /// unchanged, and the texture's layout.
    @Test func probesMadeFromACubeMapHaveItsIrradiance() throws {
        let reference = try Self.reference.get()
        let reflective = Self.cube { _, _, _ in [255, 128, 64, 255] }
        let probe = try #require(LightProbe.lightProbe(textureSize: 8, location: ModelTransform(), lightsToConsider: [],
                                                       objectsToConsider: [], reflectiveCubemap: reflective,
                                                       irradianceCubemap: Self.cube(4) { _, _, _ in [9, 9, 9, 9] }))
        #expect(Double(probe.lightType.rawValue) == (try reference.value("made.lightType")))
        #expect(Double(probe.sphericalHarmonicsLevel) == (try reference.value("made.level")))
        let ours = try #require(probe.sphericalHarmonicsCoefficients)
        let theirs = try reference.floats("made.coefficients")
        #expect(ours.count == theirs.count)
        #expect(abs(ours[0] - theirs[0]) < 1e-3, "red's constant term")
        let irradiance = try #require(probe.irradianceTexture)
        #expect([Double(irradiance.dimensions.x), Double(irradiance.dimensions.y), Double(irradiance.rowStride),
                 Double(irradiance.channelCount), Double(irradiance.channelEncoding?.rawValue ?? 0), Double(irradiance.mipLevelCount)]
                == (try reference.values("made.irradiance")))
        #expect(irradiance.isCube && !irradiance.hasAlphaValues)
        #expect(probe.reflectiveTexture === reflective)
        #expect(LightProbe.lightProbe(textureSize: 8, location: ModelTransform(), lightsToConsider: [], objectsToConsider: [],
                                      reflectiveCubemap: nil, irradianceCubemap: nil) == nil)
    }

    // MARK: Placement

    final class Source: LightProbeIrradianceDataSource {
        var boundingBox = BoundingBox(min: SIMD3(-1, -1, -1), max: SIMD3(1, 1, 1))
        var sphericalHarmonicsLevel: Int { 2 }
        func sphericalHarmonicsCoefficients(at position: SIMD3<Float>) -> [Float] { [Float](repeating: position.x, count: 27) }
    }

    @Test(arguments: [Float(0.25), 0.5, 1, 2, 3])
    func uniformGridsStepByTheDensity(_ density: Float) throws {
        let reference = try Self.reference.get()
        let probes = ModelAsset.placeLightProbes(density: density, heuristic: .uniformGrid, dataSource: Source())
        let label = "place.\(density).0"
        #expect(Double(probes.count) == (try reference.value(label + ".count")))
        #expect(probes.map { Double($0.sphericalHarmonicsLevel) } == (try reference.values(label + ".levels")))
        let positions = probes.flatMap { probe -> [Float] in
            let t = probe.transform?.matrix.columns.3 ?? .zero
            return [t.x, t.y, t.z]
        }
        #expect(close(positions, try reference.floats(label + ".positions")))
        // Model I/O's other heuristic places its probes elsewhere in the region, also without harmonics.
        let placed = ModelAsset.placeLightProbes(density: density, heuristic: .irradianceDistribution, dataSource: Source())
        #expect(placed.allSatisfy { $0.sphericalHarmonicsLevel == 0 && $0.sphericalHarmonicsCoefficients == nil })
        #expect(ModelAsset.placeLightProbes(density: 0, heuristic: .uniformGrid, dataSource: Source()).isEmpty)
    }

    // MARK: Photometric lights

    static func profile(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "ies", subdirectory: "Fixtures/assets"))
    }

    @Test(arguments: ["spot", "narrow", "doubled", "uniform", "dark"])
    func profilesLightAsModelIOs(_ file: String) throws {
        let reference = try Self.reference.get()
        let light = try #require(PhotometricLight(iesProfile: try Self.profile(file)))
        #expect(Double(light.lightType.rawValue) == (try reference.value("\(file).lightType")))
        // The default 6500 K color is within PhysicallyPlausibleLight.color(temperature:)'s approximation of Model
        // I/O's; the rest is checked with Model I/O's color.
        let color = try reference.floats("\(file).color")
        #expect(close([light.color.x, light.color.y, light.color.z, light.color.w], color, tolerance: 0.01))
        light.color = SIMD4(color[0], color[1], color[2], color[3])
        let properties = try reference.floats("\(file).properties")
        #expect(abs(light.lumens - properties[0]) <= max(0.5, properties[0] * 1e-3), "lumens \(light.lumens)")
        #expect([light.innerConeAngle, light.outerConeAngle, light.attenuationStartDistance, light.attenuationEndDistance]
                == Array(properties[1...]))
        for point in [SIMD3<Float>(0, 0, -3), SIMD3(0, -3, 0), SIMD3(0, 0, 3), SIMD3(1, 0, -3), SIMD3(0, 1, -3), SIMD3(1, 1, -2)] {
            let irradiance = light.irradiance(at: point)
            #expect(Self.matches([irradiance.x, irradiance.y, irradiance.z, irradiance.w],
                                 try reference.floats("\(file).irradiance.\(point.x).\(point.y).\(point.z)"), tolerance: 1e-3),
                    "\(file) at \(point): \(irradiance)")
        }

        light.generateCubemap(fromLight: 8)
        let cube = try #require(light.lightCubeMap)
        #expect([Double(cube.dimensions.x), Double(cube.dimensions.y), Double(cube.rowStride), Double(cube.channelCount),
                 Double(cube.channelEncoding?.rawValue ?? 0), Double(cube.mipLevelCount)] == (try reference.values("\(file).cube")))
        #expect(cube.isCube && !cube.hasAlphaValues && cube.name.isEmpty)
        let texels = try #require(cube.texelDataWithTopLeftOrigin())
        let theirs = try reference.values("\(file).cube.topLeft")
        #expect(texels.count == theirs.count)
        // Model I/O truncates each component to a byte, so a component can land one either side.
        let largest = zip(texels, theirs).map { abs(Double($0) - $1) }.max() ?? 0
        #expect(largest <= 1, "\(file) cube texels differ by \(largest)")

        light.generateSphericalHarmonics(fromLight: 2)
        #expect([Double(light.sphericalHarmonicsLevel)] + (light.sphericalHarmonicsCoefficients ?? []).map(Double.init)
                == (try reference.values("\(file).harmonics")))

        let texture = light.generateTexture(16)
        #expect([Double(texture.dimensions.x), Double(texture.dimensions.y), Double(texture.rowStride), Double(texture.channelCount),
                 Double(texture.channelEncoding?.rawValue ?? 0), Double(texture.mipLevelCount)] == (try reference.values("\(file).texture")))
        // Profiles the same all around match texel for texel, within the byte Model I/O's rounding can tip a value
        // into.
        if texture.dimensions.y == 1 {
            let ours = (texture.texelDataWithTopLeftOrigin() ?? []).map(Double.init)
            let theirs = try reference.values("\(file).texture.topLeft")
            #expect(ours.count == theirs.count && zip(ours, theirs).allSatisfy { abs($0 - $1) <= 1 }, "\(file): \(ours)")
        }
    }

    @Test func profilesParseTheirHeaderAndData() throws {
        let profile = try #require(IESProfile(String(contentsOf: try Self.profile("spot"), encoding: .utf8)))
        #expect(profile.keywords.first == "IESNA:LM-63-2002" && profile.keywords.contains("[LUMCAT] SPOT-30"))
        #expect(profile.verticalAngles == [0, 10, 20, 30, 40, 60, 90] && profile.horizontalAngles == [0, 90, 180])
        #expect(profile.candela(vertical: 0, horizontal: 0) == 1000)
        #expect(profile.candela(vertical: 15, horizontal: 45) == 787.5)
        // Mirrored across the 0–180 plane.
        #expect(profile.candela(vertical: 20, horizontal: 270) == 700)
        #expect(IESProfile("not a profile") == nil)
        #expect(PhotometricLight(iesProfile: "IESNA:LM-63-2002\nTILT=NONE\n1 1000 1 2") == nil)
    }
}

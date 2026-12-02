import Foundation
import Testing
import SceneCore
@testable import SceneModel

/// Ambient occlusion and light maps, against what Model I/O baked onto the same scenes
/// (`Fixtures/oracle/operation-bake.json`, made by `Tools/modelio-oracle`).
@Suite struct BakingTests {
    /// A transform at `(x, y, z)`, turned by `angle` radians about the x axis.
    static func placed(_ x: Float, _ y: Float, _ z: Float, turningX angle: Float = 0) -> ModelTransform {
        ModelTransform(matrix: Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, cos(angle), sin(angle), 0),
                                         SIMD4(0, -sin(angle), cos(angle), 0), SIMD4(x, y, z, 1)))
    }

    static func box(at position: SIMD3<Float> = SIMD3(0, 0.5, 0)) -> ModelMesh {
        let box = ModelMesh.box(extent: SIMD3(1, 1, 1))
        box.transform = placed(position.x, position.y, position.z)
        return box
    }

    static func plane(segments: SIMD2<UInt32> = SIMD2(4, 4)) -> ModelMesh {
        ModelMesh.plane(extent: SIMD3(4, 0, 4), segments: segments)
    }

    static func light(_ type: LightType, _ transform: ModelTransform = placed(0, 3, 0)) -> PhysicallyPlausibleLight {
        let light = PhysicallyPlausibleLight()
        light.lightType = type
        light.color = SIMD4(1, 0.5, 0.25, 1)
        light.transform = transform
        return light
    }

    static func recorded(_ label: String) throws -> OracleReference.Mesh {
        try #require(OracleReference.named("operation-bake").objects.first { $0.label == label }?.mesh, "no \(label)")
    }

    /// Checks what Model I/O and this must agree on exactly: vertices made unique, in the same order, and the
    /// attributes, buffers and materials that come out.
    static func expectSameLayout(_ mesh: ModelMesh, _ expected: OracleReference.Mesh, _ label: String) throws {
        #expect(mesh.vertexCount == expected.vertexCount, "\(label)")
        #expect(mesh.vertexDescriptor.validAttributes.map(\.name) == expected.attributes.map(\.name), "\(label)")
        #expect(mesh.vertexDescriptor.validAttributes.map(\.format.rawValue) == expected.attributes.map(\.format), "\(label)")
        #expect(mesh.vertexBuffers.map(\.length) == expected.vertexBuffers.map(\.length), "\(label)")
        let positions = try #require(mesh.attributeValues(named: VertexAttributeName.position)).flatMap { [$0.x, $0.y, $0.z] }
        #expect(close(positions, try #require(expected.attribute("position")).values), "\(label) positions")
        #expect(mesh.submeshes.map { $0.material?.name } == expected.submeshes.map { $0.material?.name }, "\(label)")
        for (submesh, recorded) in zip(mesh.submeshes, expected.submeshes) {
            let textures = recorded.material?.properties.filter { $0.type == MaterialPropertyType.texture.rawValue } ?? []
            for property in textures {
                let ours = try #require(submesh.material?.property(named: property.name), "\(label) \(property.name)")
                #expect(ours.semantic.rawValue == property.semantic && ours.type.rawValue == property.type, "\(label)")
            }
        }
    }

    // MARK: Ambient occlusion

    /// Model I/O's ray directions aren't reproduced, so values differ by a few of the occluded fraction's steps;
    /// these bounds hold with room to spare.
    @Test(arguments: ["ao-rays-16", "ao-rays-64", "ao-rays-81", "ao-rays-256", "ao-attenuation-0.5", "ao-attenuation-1"])
    func occlusionIsCloseToModelIOs(_ label: String) throws {
        // Rays, attenuation, and bounds on the mean and largest differences.
        let (rays, attenuation, mean, maximum): (Int, Float, Float, Float) = switch label {
        case "ao-rays-16": (16, 0, 0.08, 0.13)
        case "ao-rays-64": (64, 0, 0.04, 0.13)
        case "ao-rays-81": (81, 0, 0.04, 0.07)
        case "ao-rays-256": (256, 0, 0.03, 0.08)
        case "ao-attenuation-0.5": (64, 0.5, 0.02, 0.08)
        default: (64, 1, 0, 0)
        }
        let mesh = Self.plane()
        #expect(mesh.generateAmbientOcclusionVertexColors(raysPerSample: rays, attenuationFactor: attenuation,
                                                          objectsToConsider: [Self.box()], vertexAttributeNamed: "ao"))
        try expectOcclusion(mesh, label, mean, maximum)
    }

    @Test func occlusionAtAQualityIsCloseToModelIOs() throws {
        let mesh = Self.plane()
        #expect(mesh.generateAmbientOcclusionVertexColors(quality: 0.5, attenuationFactor: 0,
                                                          objectsToConsider: [Self.box()], vertexAttributeNamed: "ao"))
        try expectOcclusion(mesh, "ao-quality-0.5", 0.03, 0.08)
    }

    func expectOcclusion(_ mesh: ModelMesh, _ label: String, _ mean: Float, _ maximum: Float) throws {
        let expected = try Self.recorded(label)
        try Self.expectSameLayout(mesh, expected, label)
        let ours = try #require(mesh.attributeValues(named: "ao"))
        #expect(ours.allSatisfy { $0.x == $0.y && $0.y == $0.z })
        let theirs = try #require(expected.attribute("ao")).values
        let differences = zip(ours.map(\.x), stride(from: 0, to: theirs.count, by: 3).map { theirs[$0] }).map { abs($0 - $1) }
        #expect(differences.count == expected.vertexCount)
        let average = differences.reduce(0, +) / Float(max(differences.count, 1))
        #expect(average <= mean + 1e-6, "\(label) mean difference \(average)")
        #expect(differences.max() ?? 0 <= maximum + 1e-6, "\(label) largest difference \(differences.max() ?? 0)")
    }

    @Test func occlusionOfAMeshWithoutPositionsFails() {
        let mesh = ModelMesh()
        #expect(!mesh.generateAmbientOcclusionVertexColors(raysPerSample: 16, attenuationFactor: 0, objectsToConsider: [],
                                                           vertexAttributeNamed: "ao"))
    }

    @Test func occlusionTextureIsAttachedAsModelIOAttachesIt() throws {
        let mesh = Self.plane(segments: SIMD2(2, 2))
        #expect(mesh.generateAmbientOcclusionTexture(size: SIMD2(16, 16), raysPerSample: 16, attenuationFactor: 0,
                                                     objectsToConsider: [Self.box()], vertexAttributeNamed: "aoUV",
                                                     materialPropertyNamed: "aoMap"))
        try Self.expectSameLayout(mesh, Self.recorded("ao-texture"), "ao-texture")
        let texture = try #require(mesh.submeshes.first?.material?.property(named: "aoMap")?.textureSamplerValue?.texture)
        #expect(texture.name == "$ao-0" && texture.dimensions == SIMD2(16, 16) && texture.channelCount == 1)
        let texels = try #require(texture.texelDataWithTopLeftOrigin())
        #expect(texels.count == 256)
        // The plane is covered, mostly unoccluded, and darker where the box stands on it.
        let covered = texels.filter { $0 > 0 }
        #expect(covered.count > 64 && covered.contains(255) && covered.contains { $0 < 200 })
    }

    @Test func bakedTexturesDoubleInSizeWithEveryQuarterOfQuality() {
        // Recorded from Model I/O's `generateAmbientOcclusionTextureWithQuality:…`.
        for (quality, side) in [(Float(0), Int32(128)), (0.1, 128), (0.2, 256), (0.25, 256), (0.45, 512), (0.5, 512),
                                (0.75, 1024), (1, 2048)] {
            #expect(ModelMesh.bakedTextureSize(quality: quality) == SIMD2(side, side), "\(quality)")
        }
    }

    // MARK: Light maps

    static func plainLight() -> ModelLight {
        let light = ModelLight()
        light.lightType = .point
        light.transform = placed(0, 3, 0)
        return light
    }

    static let lightMapLabels = ["lm-point", "lm-spot-down", "lm-spot-sideways", "lm-directional-down", "lm-ambient",
                                 "lm-plain", "lm-two", "lm-none", "lm-occluded"]

    /// The lights and occluders of each recorded light map.
    static func lightMapScene(_ label: String) -> (lights: [ModelLight], objects: [ModelObject]) {
        switch label {
        case "lm-point": ([light(.point)], [])
        case "lm-spot-down": ([light(.spot, placed(0, 3, 0, turningX: -.pi / 2))], [])
        case "lm-spot-sideways": ([light(.spot)], [])
        case "lm-directional-down": ([light(.directional, placed(0, 3, 0, turningX: -.pi / 2))], [])
        case "lm-ambient": ([light(.ambient)], [])
        case "lm-plain": ([plainLight()], [])
        case "lm-two": ([light(.point), light(.point)], [])
        case "lm-occluded": ([light(.point)], [box(at: SIMD3(1, 1.5, 1))])
        default: ([], [])
        }
    }

    @Test(arguments: lightMapLabels)
    func lightMapMatchesModelIOs(_ label: String) throws {
        let (lights, objects) = Self.lightMapScene(label)
        let mesh = Self.plane(segments: SIMD2(2, 2))
        #expect(mesh.generateLightMapVertexColors(lightsToConsider: lights, objectsToConsider: objects, vertexAttributeNamed: "lm"))
        let expected = try Self.recorded(label)
        try Self.expectSameLayout(mesh, expected, label)
        let ours = try #require(mesh.attributeValues(named: "lm")).flatMap { [$0.x, $0.y, $0.z] }
        #expect(close(ours, try #require(expected.attribute("lm")).values, tolerance: 1e-4), "\(label)")
    }

    @Test func lightMapTextureIsAttachedAsModelIOAttachesIt() throws {
        let mesh = Self.plane(segments: SIMD2(2, 2))
        #expect(mesh.generateLightMapTexture(size: SIMD2(16, 16), lightsToConsider: [Self.light(.point)], objectsToConsider: [],
                                             vertexAttributeNamed: "lmUV", materialPropertyNamed: "lightMap"))
        try Self.expectSameLayout(mesh, Self.recorded("lm-texture"), "lm-texture")
        let texture = try #require(mesh.submeshes.first?.material?.property(named: "lightMap")?.textureSamplerValue?.texture)
        #expect(texture.name == "$ao-0" && texture.dimensions == SIMD2(16, 16) && texture.channelCount == 4)
        let texels = try #require(texture.texelDataWithTopLeftOrigin())
        #expect(texels.count == 16 * 16 * 4)
        // Covered texels are opaque and lit between the corners' 0.705 and the middle's 0.98 of the light's color.
        let covered = stride(from: 0, to: texels.count, by: 4).filter { texels[$0 + 3] == 255 }
        #expect(covered.count > 64)
        for offset in covered {
            #expect(texels[offset] >= 175 && texels[offset] <= 251, "red \(texels[offset])")
            #expect(abs(Int(texels[offset]) - 2 * Int(texels[offset + 1])) <= 2, "red is twice green")
        }
    }

    // MARK: Irradiance

    /// Values recorded from `MDLPhysicallyPlausibleLight.irradianceAtPoint:` for a white light at the origin.
    @Test func physicallyPlausibleIrradianceMatchesModelIOs() {
        let point = PhysicallyPlausibleLight()
        point.lightType = .point
        point.color = SIMD4(1, 1, 1, 1)
        for (distance, value) in [(Float(0), Float(1)), (1, 1), (2, 0.989975), (10, 0.911593), (100, 0.252519),
                                  (199, 0.000025), (200, 0), (250, 0)] {
            #expect(abs(point.irradiance(at: SIMD3(distance, 0, 0)).x - value) < 1e-5, "point at \(distance)")
        }
        point.attenuationStartDistance = 2
        point.attenuationEndDistance = 12
        for (distance, value) in [(Float(2), Float(1)), (3, 0.81), (7, 0.25), (12, 0)] {
            #expect(abs(point.irradiance(at: SIMD3(distance, 0, 0)).x - value) < 1e-5, "point from 2 to 12 at \(distance)")
        }

        let spot = PhysicallyPlausibleLight()
        spot.color = SIMD4(1, 1, 1, 1)
        for (position, value) in [(SIMD3<Float>(0, 0, -3), Float(0.980001)), (SIMD3(0, 0, 3), 0), (SIMD3(0, -3, 0), 0),
                                  (SIMD3(1, 0, -3), 0.978387), (SIMD3(2, 0, -3), 0.489587), (SIMD3(3, 0, -3), 0)] {
            #expect(abs(spot.irradiance(at: position).x - value) < 1e-5, "spot at \(position)")
        }

        let directional = PhysicallyPlausibleLight()
        directional.lightType = .directional
        directional.color = SIMD4(1, 1, 1, 1)
        #expect(directional.irradiance(at: SIMD3(5, 5, 5)) == SIMD4(1, 1, 1, 1))

        let moved = PhysicallyPlausibleLight()
        moved.lightType = .point
        moved.color = SIMD4(1, 1, 1, 1)
        moved.transform = Self.placed(0, 3, 0)
        #expect(abs(moved.irradiance(at: .zero).x - 0.980001) < 1e-5)

        let tinted = PhysicallyPlausibleLight()
        tinted.lightType = .point
        tinted.color = SIMD4(0.5, 0.2, 1, 0.5)
        #expect(close(Array(tinted.irradiance(at: SIMD3(3, 0, 0))), [0.49, 0.196, 0.980001, 0.5]))
    }
}

private extension Array where Element == Float {
    init(_ vector: SIMD4<Float>) { self = [vector.x, vector.y, vector.z, vector.w] }
}

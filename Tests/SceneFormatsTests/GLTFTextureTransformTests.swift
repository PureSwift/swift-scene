import Foundation
import Testing
import SceneCore
import SceneFormats
import SceneGraph

@Suite struct GLTFTextureTransformTests {
    private func input(_ transform: [String: Any], slot: String = "baseColorTexture") throws -> [UInt8] {
        let image = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255,255,255,255])
        let uri = "data:image/png;base64," + Data(try PNGEncoder.encode(image)).base64EncodedString()
        let info: [String: Any] = ["index": 0, "texCoord": 1, "extensions": ["KHR_texture_transform": transform]]
        let material: [String: Any] = ["baseColorTexture", "metallicRoughnessTexture"].contains(slot) ? ["pbrMetallicRoughness": [slot: info]] : [slot: info]
        let positions: [Float] = [0,0,0, 1,0,0, 0,1,0, 0,0, 1,0, 0,1]
        let buffer = positions.withUnsafeBytes { Data($0).base64EncodedString() }
        return Array(try JSONSerialization.data(withJSONObject: [
            "asset": ["version": "2.0"], "extensionsRequired": ["KHR_texture_transform"],
            "images": [["uri": uri]], "textures": [["source": 0]], "materials": [material],
            "buffers": [["byteLength": 60, "uri": "data:application/octet-stream;base64," + buffer]],
            "bufferViews": [["buffer": 0, "byteLength": 36], ["buffer": 0, "byteOffset": 36, "byteLength": 24]],
            "accessors": [["bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"],
                          ["bufferView": 1, "componentType": 5126, "count": 3, "type": "VEC2"]],
            "meshes": [["primitives": [["attributes": ["POSITION": 0, "TEXCOORD_0": 1, "TEXCOORD_1": 1], "material": 0]]]],
            "nodes": [["mesh": 0]], "scenes": [["nodes": [0]]], "scene": 0
        ]))
    }

    @Test func defaultsAndCoordinateOverride() throws {
        // The extension can override the texture info coordinate set.
        _ = try GLTFDecoder().decodeScene(input([:]))
        _ = try GLTFDecoder().decodeScene(input(["texCoord": 0, "scale": [2,-1], "offset": [0.25,0.5]]))
        _ = try GLTFDecoder().decodeScene(input(["texCoord": 0, "scale": [0,0]]))
    }

    @Test func malformedAndUnsupportedTransforms() throws {
        let variants: [[String: Any]] = [
            ["texCoord": 2], ["texCoord": 0, "scale": [2]],
            ["texCoord": 0, "offset": [1,2,3]]
        ]
        for variant in variants {
            let bytes = try input(variant)
            #expect(throws: SceneFormatError.self) { try GLTFDecoder().decodeScene(bytes) }
        }
    }

    @Test(arguments: [0, 1], ["baseColorTexture", "metallicRoughnessTexture", "emissiveTexture", "normalTexture", "occlusionTexture"])
    func acceptsTransformsOnEverySlot(channel: Int, slot: String) throws {
        _ = try GLTFDecoder().decodeScene(input(["texCoord": channel, "scale": [2,-1], "offset": [0.25,0.5]], slot: slot))
    }
    @Test(arguments: [0, 1], ["baseColorTexture", "metallicRoughnessTexture", "emissiveTexture", "normalTexture", "occlusionTexture"])
    func rotationUsesScaleThenRotateThenOffset(channel: Int, slot: String) throws {
        let bytes = try input(["texCoord": channel, "scale": [2,-3], "offset": [0.25,-0.125],
                               "rotation": Double.pi / 2], slot: slot)
        let scene = try GLTFDecoder().decodeScene(bytes)
        var descriptor: MaterialDescriptor?
        scene.rootNode.enumerateHierarchy { node, _ in
            if let material = node.geometry?.materials.first { descriptor = material.descriptor }
        }
        let material = try #require(descriptor)
        let property: MaterialProperty
        switch slot {
        case "baseColorTexture": property = material.diffuse
        case "metallicRoughnessTexture":
            property = material.metalness
            #expect(material.roughness == property)
        case "emissiveTexture": property = material.emission
        case "normalTexture": property = material.normal
        default: property = material.ambientOcclusion
        }
        #expect(property.mappingChannel == channel)
        let point = property.contentsTransform.transformPoint(SIMD3(0.25,0.5,0))
        #expect(abs(point.x - 1.75) < 0.00001)
        #expect(abs(point.y - 0.375) < 0.00001)
        let restored = try GLTFDecoder().decodeScene(GLBEncoder().encodeScene(scene))
        let restoredMaterial = try firstMaterial(restored).descriptor
        let properties = [restoredMaterial.diffuse, restoredMaterial.metalness, restoredMaterial.emission,
                          restoredMaterial.normal, restoredMaterial.ambientOcclusion]
        let restoredProperty = try #require(properties.first { if case .texture = $0.contents { true } else { false } })
        let restoredPoint = restoredProperty.contentsTransform.transformPoint(SIMD3(0.25,0.5,0))
        #expect(abs(restoredPoint.x - point.x) < 0.00001)
        #expect(abs(restoredPoint.y - point.y) < 0.00001)
        #expect(restoredProperty.mappingChannel == channel)
    }

    private func firstMaterial(_ scene: Scene) throws -> Material {
        var result: Material?
        scene.rootNode.enumerateHierarchy { node, _ in
            if let material = node.geometry?.materials.first { result = material }
        }
        return try #require(result)
    }

    @Test(arguments: [[Float(0), 0], [0, -3], [-2, 0], [-2, 3], [-2, -3], [0.000001, 1000000]],
          [Float(-2.7), 0.3, 1.5707963])
    func rotationExportHandlesReflectionsAndCollapsedAxes(scale: [Float], angle: Float) throws {
        let scene = try GLTFDecoder().decodeScene(input(["scale": scale, "rotation": angle, "offset": [0.25,-0.5]]))
        let expected = try firstMaterial(scene).diffuse.contentsTransform
        let restored = try GLTFDecoder().decodeScene(GLBEncoder().encodeScene(scene))
        let actual = try firstMaterial(restored).diffuse.contentsTransform
        for column in 0..<4 {
            let magnitude = max(abs(expected[row: 0, column: column]), abs(expected[row: 1, column: column]))
            for row in 0..<4 {
                #expect(abs(actual[row: row, column: column] - expected[row: row, column: column]) <= max(magnitude * 0.00001, Float.leastNonzeroMagnitude))
            }
        }
    }

    @Test func rejectsShearAndNonAffineTextureMatrices() throws {
        let scene = try GLTFDecoder().decodeScene(input([:]))
        let material = try firstMaterial(scene)
        for element in [(0,1), (3,0), (2,3)] {
            var transform = Matrix4x4.identity
            transform[row: element.0, column: element.1] = 0.5
            material.diffuse.contentsTransform = transform
            #expect(throws: SceneFormatError.self) { try GLBEncoder().encodeScene(scene) }
        }
        var transform = Matrix4x4.identity
        transform[row: 0, column: 0] = 1e20
        transform[row: 0, column: 1] = 0.25
        material.diffuse.contentsTransform = transform
        #expect(throws: SceneFormatError.self) { try GLBEncoder().encodeScene(scene) }
    }

}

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
        let positions: [Float] = [0,0,0, 1,0,0, 0,1,0]
        let buffer = positions.withUnsafeBytes { Data($0).base64EncodedString() }
        return Array(try JSONSerialization.data(withJSONObject: [
            "asset": ["version": "2.0"], "extensionsRequired": ["KHR_texture_transform"],
            "images": [["uri": uri]], "textures": [["source": 0]], "materials": [material],
            "buffers": [["byteLength": 36, "uri": "data:application/octet-stream;base64," + buffer]],
            "bufferViews": [["buffer": 0, "byteLength": 36]],
            "accessors": [["bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"]],
            "meshes": [["primitives": [["attributes": ["POSITION": 0], "material": 0]]]],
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
    }

}

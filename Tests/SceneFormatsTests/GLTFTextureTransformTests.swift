import Foundation
import Testing
import SceneCore
import SceneFormats

@Suite struct GLTFTextureTransformTests {
    private func input(_ transform: [String: Any], slot: String = "baseColorTexture") throws -> [UInt8] {
        let image = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255,255,255,255])
        let uri = "data:image/png;base64," + Data(try PNGEncoder.encode(image)).base64EncodedString()
        let info: [String: Any] = ["index": 0, "texCoord": 1, "extensions": ["KHR_texture_transform": transform]]
        let material: [String: Any] = ["baseColorTexture", "metallicRoughnessTexture"].contains(slot) ? ["pbrMetallicRoughness": [slot: info]] : [slot: info]
        return Array(try JSONSerialization.data(withJSONObject: [
            "asset": ["version": "2.0"], "extensionsRequired": ["KHR_texture_transform"],
            "images": [["uri": uri]], "textures": [["source": 0]], "materials": [material]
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
            ["texCoord": 0, "offset": [1,2,3]], ["texCoord": 0, "rotation": 0.5]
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
}

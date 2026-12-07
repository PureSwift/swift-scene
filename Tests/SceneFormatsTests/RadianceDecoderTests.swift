import Testing
import SceneCore
@testable import SceneFormats

/// Radiance `.hdr` images: their header, their pixels flat or run-length encoded, and the light they hold.
@Suite("Radiance images")
struct RadianceDecoderTests {

    static func header(width: Int, height: Int) -> [UInt8] {
        Array("#?RADIANCE\n# made for a test\nFORMAT=32-bit_rle_rgbe\nEXPOSURE=1\n\n-Y \(height) +X \(width)\n".utf8)
    }

    static func floats(_ image: ImageBuffer) -> [SIMD4<Float>] {
        image.pixels.withUnsafeBytes { raw in
            (0..<(image.width * image.height)).map { index in
                SIMD4((0..<4).map { raw.loadUnaligned(fromByteOffset: index * 16 + $0 * 4, as: Float.self) })
            }
        }
    }

    @Test("Adaptive run-length rows decode to linear light, brighter than white where the exponent says")
    func adaptive() throws {
        // A row of 8 in runs: red 128, green 64, blue 32, all at exponent 129 (×2⁻⁷); then a row of literals.
        var bytes = Self.header(width: 8, height: 2)
        bytes += [2, 2, 0, 8]
        for value: UInt8 in [128, 64, 32, 129] { bytes += [128 + 8, value] }
        bytes += [2, 2, 0, 8]
        for channel in 0..<4 { bytes += [8] + (0..<8).map { channel == 3 ? 136 : UInt8($0 * 16) } }
        let image = try RadianceDecoder.decode(bytes)
        #expect(image.width == 8 && image.height == 2 && image.format == .rgba32Float)
        let pixels = Self.floats(image)
        #expect(pixels[0] == SIMD4(1, 0.5, 0.25, 1))
        #expect(pixels[7] == SIMD4(1, 0.5, 0.25, 1))
        // Exponent 136 is ×1: mantissas as they are.
        #expect(pixels[8 + 3] == SIMD4(48, 48, 48, 1))
    }

    @Test("Flat pixels, a repeat of the previous one, and a zero exponent as black")
    func flat() throws {
        var bytes = Self.header(width: 4, height: 1)
        bytes += [128, 128, 128, 129, 1, 1, 1, 2, 200, 100, 50, 0]
        let pixels = Self.floats(try RadianceDecoder.decode(bytes))
        #expect(pixels == [SIMD4(1, 1, 1, 1), SIMD4(1, 1, 1, 1), SIMD4(1, 1, 1, 1), SIMD4(0, 0, 0, 1)])
    }

    @Test("The image loader knows a Radiance file by its signature; other layouts and short files are refused")
    func loading() throws {
        var bytes = Self.header(width: 1, height: 1)
        bytes += [128, 0, 0, 129]
        #expect(TextureImageLoader.decode(bytes)?.format == .rgba32Float)
        #expect(throws: SceneFormatError.self) { try RadianceDecoder.decode(Array("#?RADIANCE\n\n+Y 1 +X 1\n".utf8)) }
        #expect(throws: SceneFormatError.self) { try RadianceDecoder.decode(Self.header(width: 2, height: 1) + [1, 2, 3]) }
    }
}

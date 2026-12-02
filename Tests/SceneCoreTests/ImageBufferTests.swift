import Testing
import SceneCore

@Suite struct ImageBufferTests {

    @Test func equalImagesHashTheSame() {
        let pixels = (0..<(512 * 512 * 4)).map { UInt8(truncatingIfNeeded: $0) }
        let a = ImageBuffer(width: 512, height: 512, format: .rgba8, pixels: pixels)
        let b = ImageBuffer(width: 512, height: 512, format: .rgba8, pixels: Array(pixels))
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
    }

    @Test func imagesDifferingOnlyBetweenSamplesStayDistinctKeys() {
        let pixels = [UInt8](repeating: 7, count: 256 * 256 * 4)
        var changed = pixels
        changed[1] = 8
        let a = ImageBuffer(width: 256, height: 256, format: .rgba8, pixels: pixels)
        let b = ImageBuffer(width: 256, height: 256, format: .rgba8, pixels: changed)
        #expect(a != b)
        let keys: Set = [a, b]
        #expect(keys.count == 2)
    }

    @Test func sizeAndFormatTellImagesApart() {
        let pixels = [UInt8](repeating: 1, count: 16)
        let square = ImageBuffer(width: 2, height: 2, format: .rgba8, pixels: pixels)
        let wide = ImageBuffer(width: 4, height: 1, format: .rgba8, pixels: pixels)
        let grey = ImageBuffer(width: 4, height: 4, format: .r8, pixels: pixels)
        #expect(Set([square, wide, grey]).count == 3)
    }
}

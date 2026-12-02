import Testing
import SceneCore

@Suite struct ImageBufferOpacityTests {

    @Test func opaqueWhenEveryAlphaIsFull() {
        #expect(ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [1, 2, 3, 255, 4, 5, 6, 255]).isOpaque)
        #expect(!ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [1, 2, 3, 255, 4, 5, 6, 254]).isOpaque)
        #expect(!ImageBuffer(width: 1, height: 1, format: .argb8, pixels: [0, 255, 255, 255]).isOpaque)
        #expect(ImageBuffer(width: 1, height: 1, format: .rgb8, pixels: [0, 0, 0]).isOpaque)
    }

    @Test func paddingAtRowEndsIsIgnored() {
        // Two rows of one pixel, padded to eight bytes with zeros.
        let image = ImageBuffer(width: 1, height: 2, format: .rgba8, bytesPerRow: 8, pixels: [9, 9, 9, 255, 0, 0, 0, 0, 9, 9, 9, 255, 0, 0, 0, 0])
        #expect(image.isOpaque)
    }

    @Test func floatAlphaBelowOneIsTranslucent() {
        func image(alpha: Float) -> ImageBuffer {
            let values: [Float] = [1, 1, 1, alpha]
            return ImageBuffer(width: 1, height: 1, format: .rgba32Float, pixels: values.withUnsafeBytes { Array($0) })
        }
        #expect(image(alpha: 1).isOpaque)
        #expect(!image(alpha: 0.5).isOpaque)
    }
}

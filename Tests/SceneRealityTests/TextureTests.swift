import Foundation
import Testing
@testable import SceneReality
import SceneCore
#if canImport(Metal)
import Metal
#endif

@Suite("Textures, cubes and what Metal writes")
struct TextureTests {

    static let colors: [[UInt8]] = [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [255, 255, 0, 255], [0, 255, 255, 255], [255, 0, 255, 255]]

    static func image(_ width: Int, _ height: Int, _ pixel: (Int, Int) -> [UInt8]) -> ImageBuffer {
        ImageBuffer(width: width, height: height, format: .rgba8,
                    pixels: (0..<height).flatMap { y in (0..<width).flatMap { x in pixel(x, y) } })
    }

    // As RealityKit reports for the same images.
    @Test("Textures say what they are")
    func properties() throws {
        let image = Self.image(8, 8) { _, _ in [1, 2, 3, 255] }
        for (semantic, format) in [(.color, 71), (.raw, 70), (.scalar, 10), (.normal, 70), (.hdrColor, 71)] as [(TextureResource.Semantic, UInt)] {
            let texture = try TextureResource(image: image, options: .init(semantic: semantic))
            #expect(texture.pixelFormat.rawValue == format && texture.mipmapLevelCount == 4 && texture.textureType == .type2D)
        }
        #expect(try TextureResource(image: image, options: .init(semantic: .color, compression: .none, mipmapsMode: .none)).mipmapLevelCount == 1)
        let array = try TextureResource.texture2DArray(slices: [image, image, image], options: .init(semantic: .color))
        #expect(array.arrayLength == 3 && array.depth == 1 && array.textureType == .type2DArray)
        let volume = try TextureResource.texture3D(slices: [image, image], options: .init(semantic: .color))
        #expect(volume.arrayLength == 1 && volume.depth == 2 && volume.textureType == .type3D)
        #expect(throws: RealityKitError.self) { try TextureResource.cube(slices: [image], options: .init(semantic: .color)) }
        #expect(throws: RealityKitError.self) {
            try TextureResource.texture3D(slices: [image, Self.image(1, 1) { _, _ in [0, 0, 0, 0] }], options: .init(semantic: .color))
        }
    }

    // The columns and rows each of RealityKit's faces comes from.
    @Test("A cube's faces are cut from rows, columns and crosses")
    func cubeLayouts() throws {
        func corners(_ width: Int, _ height: Int) throws -> [[UInt8]] {
            let cube = try TextureResource(cubeFromImage: Self.image(width, height) { [UInt8($0), UInt8($1), 0, 255] }, options: .init(semantic: .raw))
            #expect(cube.width == 4 && cube.textureType == .typeCube)
            return cube.images.map { Array($0.pixels.prefix(2)) }
        }
        #expect(try corners(16, 12) == [[0, 4], [8, 4], [4, 0], [4, 8], [12, 4], [4, 4]])
        #expect(try corners(24, 4) == (0..<6).map { [$0 * 4, 0] })
        #expect(try corners(4, 24) == (0..<6).map { [0, $0 * 4] })
        for (w, h) in [(12, 16), (12, 8)] { #expect(throws: RealityKitError.self) { try corners(w, h) } }
    }

    // Columns of four colours all round, above and below grey: which of them RealityKit's faces show.
    @Test("A cube made from all around shows what's each way, and an environment made from it is what it was")
    func equirectangular() throws {
        let around = Self.image(64, 32) { x, y in y < 8 ? [9, 9, 9, 255] : y >= 24 ? [200, 200, 200, 255] : Self.colors[x / 16] }
        let cube = try TextureResource(cubeFromEquirectangular: around, options: .init(semantic: .color))
        #expect(cube.width == 16)
        func pixel(_ face: Int, _ x: Int) -> [UInt8] { Array(cube.images[face].pixels[((8 * 16) + x) * 4..<((8 * 16) + x) * 4 + 4]) }
        // +x's left is toward +z, −x's toward −z, +z's toward −x and −z's toward +x.
        #expect([pixel(0, 1), pixel(0, 14)] == [Self.colors[3], Self.colors[2]])
        #expect([pixel(1, 1), pixel(1, 14)] == [Self.colors[1], Self.colors[0]])
        #expect([pixel(4, 1), pixel(4, 14)] == [Self.colors[0], Self.colors[3]])
        #expect([pixel(5, 1), pixel(5, 14)] == [Self.colors[2], Self.colors[1]])
        #expect(Array(cube.images[2].pixels[(8 * 16 + 8) * 4..<(8 * 16 + 8) * 4 + 3]) == [9, 9, 9])

        let environment = try EnvironmentResource(cube: cube, options: .init())
        #expect(environment.skybox === cube)
        let light = environment.map.image
        for (index, color) in Self.colors.prefix(4).enumerated() {
            let x = light.width * (2 * index + 1) / 8, start = (light.height / 2 * light.width + x) * 4
            #expect(Array(light.pixels[start..<start + 4]) == color, "a quarter turn each, from behind on the left")
        }
        let sky = try EnvironmentResource(equirectangular: around).skybox
        #expect(sky.textureType == .typeCube && sky.images[0] == cube.images[0])
        #expect(throws: RealityKitError.self) { try EnvironmentResource(cube: TextureResource(image: around, options: .init(semantic: .color)), options: .init()) }
    }

    @Test("Values make textures by their format")
    func contents() throws {
        func first(_ format: TextureResource.Format, _ bytes: [UInt8]) throws -> ImageBuffer {
            try TextureResource(dimensions: .dimensions(width: 1, height: 1), format: format,
                                contents: .init(mipmapLevels: [.mip(data: Data(bytes), bytesPerRow: bytes.count)])).image
        }
        #expect(try first(.raw(pixelFormat: .bgra8Unorm), [1, 2, 3, 4]).pixels == [3, 2, 1, 4])
        #expect(try first(.raw(pixelFormat: .r8Unorm), [7]).pixels == [7, 0, 0, 255])
        #expect(try first(.normal(.xy, pixelFormat: .rg8Unorm), [128, 128]).pixels == [128, 128, 254, 255])
        #expect(try first(.normal(.wy, pixelFormat: .rgba8Unorm), [0, 128, 0, 128]).pixels == [128, 128, 254, 255])
        let half = try first(.raw(pixelFormat: .rg16Float), [0x00, 0x3C, 0x00, 0xC0])
        #expect(half.format == .rgba32Float && half.pixels.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } == [1, -2, 0, 1])
        #expect(throws: RealityKitError.self) { try first(.raw(pixelFormat: .invalid), [0]) }
        let faces = try TextureResource(dimensions: .dimensions(faceSize: 1), format: .color(.displayP3, pixelFormat: .rgba8Unorm),
                                        contents: .init(mipmapLevels: [.mip(data: Data(Self.colors.flatMap { $0 }), bytesPerRow: 4, bytesPerImage: 4)]))
        #expect(faces.images.map(\.pixels) == Self.colors)
    }

    #if canImport(CoreGraphics)
    @Test("A CGImage's colours arrive as they were, whatever their alpha")
    func coreGraphics() async throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        // Half-clear red, as Core Graphics keeps it: times its alpha.
        let provider = try #require(CGDataProvider(data: Data([128, 0, 0, 128, 10, 20, 30, 255]) as CFData))
        let image = try #require(CGImage(width: 2, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8, space: space,
                                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                                         decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let texture = try await TextureResource(image: image, options: .init(semantic: .color))
        #expect(texture.image.pixels == [255, 0, 0, 128, 10, 20, 30, 255])
    }
    #endif

    #if canImport(Metal)
    static func fill(_ queue: any MTLCommandQueue, _ color: MTLClearColor, _ texture: (any MTLCommandBuffer) -> any MTLTexture) throws {
        let commands = try #require(queue.makeCommandBuffer()), pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture(commands)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = color
        try #require(commands.makeRenderCommandEncoder(descriptor: pass)).endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
    }

    @Test("What commands write to a low-level texture and a queue's drawables is drawn", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func metal() throws {
        let queue = try #require(MTLCreateSystemDefaultDevice()?.makeCommandQueue())
        let low = try LowLevelTexture(descriptor: .init(pixelFormat: .rgba8Unorm, width: 4, height: 2, textureUsage: [.renderTarget, .shaderRead]))
        try Self.fill(queue, MTLClearColor(red: 1, green: 0, blue: 0, alpha: 1)) { low.replace(using: $0) }
        let texture = try TextureResource(from: low)
        #expect(texture.width == 4 && texture.image.pixels.prefix(4) == [255, 0, 0, 255])
        try Self.fill(queue, MTLClearColor(red: 0, green: 1, blue: 0, alpha: 1)) { low.replace(using: $0) }
        #expect(texture.image.pixels.suffix(4) == [0, 255, 0, 255])

        let drawables = try TextureResource.DrawableQueue(.init(pixelFormat: .bgra8Unorm, width: 4, height: 2, usage: [.renderTarget, .shaderRead],
                                                                mipmapsMode: .none, timeout: .milliseconds(20)))
        texture.replace(withDrawables: drawables)
        #expect(texture.drawableQueue === drawables && texture.image.pixels.prefix(4) == [0, 255, 0, 255])
        for blue in [1.0, 0] {
            let drawable = try drawables.nextDrawable()
            try Self.fill(queue, MTLClearColor(red: 0, green: 0, blue: blue, alpha: 1)) { _ in drawable.texture }
            #expect(texture.image.pixels.prefix(4) == (blue == 1 ? [0, 255, 0, 255] : [0, 0, 255, 255]), "not till it's presented")
            drawable.present()
            #expect(texture.image.pixels.prefix(4) == [0, 0, blue == 1 ? 255 : 0, 255])
        }
        let held = try (0..<3).map { _ in try drawables.nextDrawable() }
        #expect(throws: RealityKitError.self) { try drawables.nextDrawable() }
        #expect(held.count == 3)
    }

    @Test("A texture copies to one of Metal's", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func copying() async throws {
        let cube = try TextureResource.cube(slices: Self.colors.map { color in Self.image(2, 2) { _, _ in color } }, options: .init(semantic: .color))
        let descriptor = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .bgra8Unorm_srgb, size: 2, mipmapped: true)
        descriptor.storageMode = .shared
        descriptor.usage = [.shaderRead, .renderTarget]
        let texture = try #require(MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: descriptor))
        try await cube.copy(to: texture)
        for level in 0..<2 {
            var pixel = [UInt8](repeating: 0, count: 4)
            texture.getBytes(&pixel, bytesPerRow: 4, bytesPerImage: 4, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: level, slice: 3)
            #expect(pixel == [0, 255, 255, 255])
        }
        let copied = await withCheckedContinuation { done in cube.copyAsync(to: texture) { done.resume(returning: $0 == nil) } }
        #expect(copied)
        descriptor.width = 4
        descriptor.height = 4
        let larger = try #require(MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: descriptor))
        let failed = await withCheckedContinuation { done in cube.copyAsync(to: larger) { done.resume(returning: $0 != nil) } }
        #expect(failed)
    }
    #endif
}

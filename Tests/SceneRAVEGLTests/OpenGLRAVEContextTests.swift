import Foundation
import SceneRAVE
import SceneRAVEGL
import SceneSDL
import SDL3Swift
import Testing

private func vertex(_ x: Float, _ y: Float, _ z: Float = 0.5, _ color: (Float, Float, Float, Float) = (1, 1, 1, 1)) -> RAVEVertex {
    RAVEVertex(x: x, y: y, z: z, red: color.0, green: color.1, blue: color.2, alpha: color.3)
}

/// What OpenGL draws, against what `RAVEContext` does.
@Suite(.serialized) @MainActor struct OpenGLRAVEContextTests {

    /// Each way to draw there is here: a hidden window of SDL's, and EGL.
    private static let made = Result { try makeDevices() }
    private static func devices() throws -> [(name: String, device: RAVEGLDevice)] { try made.get() }

    private static func makeDevices() throws -> [(name: String, device: RAVEGLDevice)] {
        var devices: [(String, RAVEGLDevice)] = []
        if (try? SDL.initialize(subSystems: [.video])) != nil {
            let isES = ProcessInfo.processInfo.environment["SCENE_GL_PROFILE"] == "es"
            for profile in isES ? [.es] : [SDLRenderBackend.Profile.core, .es] {
                guard let backend = try? SDLRenderBackend(title: "RAVE", width: 1, height: 1, profile: profile, isHidden: true) else { continue }
                let device = try RAVEGLDevice(loader: { name in
                    SDL.glProcAddress(name).map { unsafeBitCast($0, to: UnsafeRawPointer.self) }
                }, dialect: profile == .core ? .openGL33 : .openGLES2, withCurrent: { body in
                    MainActor.assumeIsolated {
                        guard (try? backend.makeCurrent()) != nil else { return false }
                        body()
                        return true
                    }
                })
                devices.append(("\(profile)", device))
            }
        }
        if let device = try? RAVEGLDevice.makeWithEGL() { devices.append(("EGL", device)) }
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { #expect(!devices.isEmpty) }
        return devices
    }

    /// Draws the same with both, and compares: channels may be `tolerance` apart, and `strays` pixels anything.
    private func compare(width: Int = 32, height: Int = 24, hasDepth: Bool = true, tolerance: Int = 2, strays: Int = 0,
                         _ body: (inout any RAVEDrawing) -> Void) throws {
        var software: any RAVEDrawing = try #require(RAVEContext(width: width, height: height, hasDepth: hasDepth))
        body(&software)
        #expect(Set(software.pixels).count > 1, "nothing was drawn")
        for (name, device) in try Self.devices() {
            var context: any RAVEDrawing = try #require(try OpenGLRAVEContext(device: device, width: width, height: height, hasDepth: hasDepth))
            body(&context)
            let wrong = zip(software.pixels, context.pixels).enumerated().filter { _, pair in
                [24, 16, 8, 0].contains { abs(Int(pair.0 >> $0 & 0xFF) - Int(pair.1 >> $0 & 0xFF)) > tolerance }
            }
            let first = wrong.first.map { "(\($0.offset % width), \($0.offset / width)) \(String($0.element.0, radix: 16)) \(String($0.element.1, radix: 16))" }
            #expect(wrong.count <= strays, "\(name): \(wrong.count) pixels differ, the first \(first ?? "")")
        }
    }

    @Test func shadedTriangles() throws {
        try compare(strays: 2) { context in
            context.state.background = (1, 0, 0, 0.5)
            context.start()
            context.triangle(vertex(2.3, 1.2, 0.5, (1, 0, 0, 1)), vertex(29.1, 4.7, 0.5, (0, 1, 0, 1)), vertex(8.4, 22.6, 0.5, (0, 0, 1, 1)), textured: false)
            context.end()
        }
    }

    @Test func aStripHasNoSeams() throws {
        try compare { context in
            context.start()
            context.draw([vertex(2, 2), vertex(2, 20), vertex(30, 2), vertex(30, 20)].map {
                var vertex = $0
                vertex.alpha = 0.5
                return vertex
            }, as: .strip)
            context.end()
        }
    }

    @Test func depthsHideAndEveryFunctionCompares() throws {
        for function in [RAVEDepthFunction.none, .less, .equal, .lessOrEqual, .greater, .notEqual, .greaterOrEqual, .always] {
            try compare { context in
                context.start()
                func squares(_ color: (Float, Float, Float, Float), _ depths: [Float]) {
                    for (index, depth) in depths.enumerated() {
                        let left = Float(index * 8)
                        context.draw([vertex(left, 1, depth, color), vertex(left + 6, 1, depth, color),
                                      vertex(left, 7, depth, color), vertex(left + 6, 7, depth, color)], as: .strip)
                    }
                }
                // The same vertices for the middle ones, whose depths are then equal in OpenGL too.
                squares((1, 0, 0, 1), [0.5, 0.5, 0.5])
                context.state.depthFunction = function
                squares((0, 1, 0, 1), [0.25, 0.5, 0.75])
                context.end()
            }
        }
    }

    @Test func inverseDistancesCompareTheOtherWay() throws {
        try compare { context in
            context.state.comparesInverseW = true
            context.start()
            for (place, inverse, red) in [(0, 0.5, 1), (4, 0.25, 0), (8, 0.75, 0.5)] as [(Float, Float, Float)] {
                var corners = [vertex(place, 0), vertex(place + 12, 0), vertex(place, 12), vertex(place + 12, 12)]
                for index in corners.indices { (corners[index].inverseW, corners[index].red) = (inverse, red) }
                context.draw(corners, as: .strip)
            }
            context.end()
        }
    }

    @Test func blending() throws {
        for blend in [RAVEBlend.premultiplied, .interpolated] {
            try compare(hasDepth: false) { context in
                context.state.background = (1, 0.2, 0.4, 0.6)
                context.state.blend = blend
                context.start()
                for (place, alpha) in [(0, 0), (8, 0.3), (16, 0.7), (24, 1)] as [(Float, Float)] {
                    let color: (Float, Float, Float, Float) = (0.5, 0.25, 0.1, alpha)
                    context.draw([vertex(place, 2, 0, color), vertex(place + 10, 2, 0, color), vertex(place, 20, 0, color), vertex(place + 10, 20, 0, color)], as: .strip)
                }
                context.end()
            }
        }
    }

    @Test func pointsAndLines() throws {
        for width in [1, 2, 3, 5] as [Float] {
            // A sloping line's steps may fall a pixel either way.
            try compare(strays: 12) { context in
                context.state.width = width
                context.start()
                context.point(vertex(4.5, 4.5, 0.5, (1, 0, 0, 1)))
                context.line(vertex(8.5, 3.5), vertex(28.5, 3.5))
                context.line(vertex(3.5, 9.5), vertex(3.5, 21.5))
                context.line(vertex(8.5, 8.5, 0.5, (0, 1, 0, 1)), vertex(20.5, 20.5, 0.5, (0, 0, 1, 1)))
                context.line(vertex(28.2, 9.3), vertex(12.7, 15.1))
                context.end()
            }
        }
    }

    @Test func textures() throws {
        // Three by two, so not powers of two, a color for each, one half clear.
        let texture = RAVETexture(width: 3, height: 2, pixels: [0xFFFF_0000, 0xFF00_FF00, 0xFF00_00FF, 0xFFFF_FF00, 0x80FF_00FF, 0xFF00_FFFF])
        for operation in [[], .modulate, .highlight, .decal, [.modulate, .highlight], [.decal, .modulate]] as [RAVETextureOperation] {
            try compare(strays: 6) { context in
                context.state.texture = texture
                context.state.textureOperation = operation
                context.state.blend = .interpolated
                context.start()
                var corners: [RAVEVertex] = []
                // Farther at the right, and repeated twice down.
                for (x, y, u, v, inverse) in [(1, 1, 0, 2, 1), (31, 1, 1, 2, 0.25), (1, 23, 0, 0, 1), (31, 23, 1, 0, 0.25)] as [(Float, Float, Float, Float, Float)] {
                    var corner = vertex(x, y, 0.5, (0.5, 1, 1, 0.9))
                    (corner.inverseW, corner.uOverW, corner.vOverW) = (inverse, u * inverse, v * inverse)
                    (corner.diffuse, corner.specular) = ((0.5, 0.75, 1), (0.2, 0, 0.1))
                    corners.append(corner)
                }
                context.draw(corners, as: .strip, textured: true)
                context.end()
            }
        }
    }

    @Test func meshesAndBatchesKeepTheirOrder() throws {
        try compare { context in
            context.state.depthFunction = .none
            context.start()
            context.submit([vertex(0, 0), vertex(20, 0), vertex(0, 20), vertex(20, 20)])
            context.drawMesh(indices: [0, 1, 2, 1, 3, 2, 0, 1, 9])
            // The same state, then another, then the first again.
            for (index, blend) in [RAVEBlend.premultiplied, .interpolated, .premultiplied].enumerated() {
                context.state.blend = blend
                let color: (Float, Float, Float, Float) = (index == 0 ? 1 : 0, index == 1 ? 1 : 0, index == 2 ? 1 : 0, 1)
                let place = Float(index * 4)
                context.draw([vertex(place, place, 0, color), vertex(place + 10, place, 0, color), vertex(place, place + 10, 0, color)], as: .triangles)
            }
            context.end()
        }
    }

    @Test func framesAreShownWhenTheyEnd() throws {
        for (name, device) in try Self.devices() {
            let context = try #require(try OpenGLRAVEContext(device: device, width: 4, height: 4))
            context.state.background = (1, 1, 0, 0)
            context.start(from: nil)
            #expect(context.pixels.allSatisfy { $0 == 0 }, "\(name)")
            context.end()
            #expect(context.pixels.allSatisfy { $0 == 0xFFFF_0000 }, "\(name)")
            // With one buffer, as it goes.
            let single = try #require(try OpenGLRAVEContext(device: device, width: 4, height: 4, isDoubleBuffered: false))
            single.start(from: nil)
            single.triangle(vertex(0, 0), vertex(8, 0), vertex(0, 8))
            #expect(single.pixels.allSatisfy { $0 == 0xFFFF_FFFF }, "\(name)")
            single.triangle(vertex(0, 0, 0.1, (0, 1, 0, 1)), vertex(8, 0, 0.1, (0, 1, 0, 1)), vertex(0, 8, 0.1, (0, 1, 0, 1)))
            #expect(single.pixels.allSatisfy { $0 == 0xFF00_FF00 }, "\(name)")
        }
    }

    @Test func aFrameStartsFromAnothersImageAndDepths() throws {
        for (name, device) in try Self.devices() {
            let first = try #require(try OpenGLRAVEContext(device: device, width: 8, height: 8))
            first.state.background = (1, 0, 0, 1)
            first.start(from: nil)
            first.triangle(vertex(0, 0, 0.5, (1, 0, 0, 1)), vertex(8, 0, 0.5, (1, 0, 0, 1)), vertex(0, 8, 0.5, (1, 0, 0, 1)))
            first.end()
            var second = try #require(try OpenGLRAVEContext(device: device, width: 8, height: 8))
            second.start(from: first)
            // Behind what the first drew, and in front of its background.
            second.draw([vertex(0, 0, 0.7), vertex(8, 0, 0.7), vertex(0, 8, 0.7), vertex(8, 8, 0.7)], as: .strip)
            second.end()
            #expect(second.pixels[0] == 0xFFFF_0000 && second.pixels[63] == 0xFFFF_FFFF, "\(name)")
            #expect(first.pixels[63] == 0xFF00_00FF, "\(name)")
        }
    }

    @Test func aDeviceSaysWhatDraws() throws {
        for (name, device) in try Self.devices() { #expect(!device.renderer.isEmpty, "\(name)") }
    }

    @Test func sizesThatCannotBeAreRefused() throws {
        for (_, device) in try Self.devices() {
            #expect(try OpenGLRAVEContext(device: device, width: 0, height: 4) == nil)
            #expect(try OpenGLRAVEContext(device: device, width: 4, height: RAVEContext.maximumSize + 1) == nil)
        }
    }
}

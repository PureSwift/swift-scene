import CSDL3
import Foundation
import Testing
import SceneCore
import SceneSDL
import SDL3Swift

@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// Which OpenGL context an offscreen backend leaves current.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct OffscreenContextTests {

    private let target = RenderTargetDescriptor(width: 4, height: 4, clearColor: SIMD4(1, 0, 0, 1))

    private func red(_ backend: SDLOffscreenRenderBackend) throws -> [UInt8] {
        Array(try backend.snapshot(try backend.beginFrame(target: target)).pixels.prefix(4))
    }

    /// A missing driver falls back to another without a word, perhaps one that takes hours.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SCENE_EXPECTED_RENDERER"] != nil))
    func theExpectedDriverDraws() throws {
        let expected = try #require(ProcessInfo.processInfo.environment["SCENE_EXPECTED_RENDERER"])
        let renderer = try SDLOffscreenRenderBackend().renderer.renderer
        #expect(renderer.contains(expected), "\(renderer) draws")
    }

    /// Whether or not the driver can multisample windows.
    @Test func aWindowOpensWithMultisamplingAskedFor() throws {
        let backend = try SDLRenderBackend(title: "Multisampled", width: 4, height: 4, sampleCount: 4, isHidden: true)
        #expect(Array(try backend.snapshot(try backend.beginFrame(target: target)).pixels.prefix(4)) == [255, 0, 0, 255])
    }

    @Test func aThreadWithNoContextIsLeftWithNone() throws {
        _ = SDL_GL_MakeCurrent(nil, nil)
        let backend = try SDLOffscreenRenderBackend()
        #expect(SDL_GL_GetCurrentContext() == nil)
        for _ in 0..<2 {
            #expect(try red(backend) == [255, 0, 0, 255])
            #expect(SDL_GL_GetCurrentContext() == nil)
        }
    }

    @Test func aProgramKeepsItsOwnContext() throws {
        let program = try SDLRenderBackend(title: "Program", width: 4, height: 4, isHidden: true)
        let context = try #require(SDL_GL_GetCurrentContext()), window = SDL_GL_GetCurrentWindow()
        let backend = try SDLOffscreenRenderBackend()
        #expect(SDL_GL_GetCurrentContext() == context && SDL_GL_GetCurrentWindow() == window)
        #expect(try red(backend) == [255, 0, 0, 255])
        #expect(SDL_GL_GetCurrentContext() == context && SDL_GL_GetCurrentWindow() == window)
        withExtendedLifetime(program) {}
    }

    /// For a host to read or composite the framebuffer.
    @Test func aFrameNotReadBackLeavesItsContextCurrent() throws {
        _ = SDL_GL_MakeCurrent(nil, nil)
        let backend = try SDLOffscreenRenderBackend()
        try backend.endFrame(try backend.beginFrame(target: target))
        #expect(SDL_GL_GetCurrentContext() != nil && backend.framebuffer?.width == 4)
        _ = SDL_GL_MakeCurrent(nil, nil)
    }

    #if os(Linux)
    /// The main actor changes threads on Linux, and a backend kept between frames is used from each.
    @Test func framesAreDrawnFromOneThreadThenAnother() throws {
        _ = SDL_GL_MakeCurrent(nil, nil)
        nonisolated(unsafe) let backend = try SDLOffscreenRenderBackend()
        let target = target
        for _ in 0..<3 {
            nonisolated(unsafe) var result: Result<[UInt8], any Error>?
            let done = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                result = Result { Array(try backend.snapshot(try backend.beginFrame(target: target)).pixels.prefix(4)) }
                done.signal()
            }
            done.wait()
            #expect(try result?.get() == [255, 0, 0, 255])
            #expect(try red(backend) == [255, 0, 0, 255])
        }
    }
    #endif
}

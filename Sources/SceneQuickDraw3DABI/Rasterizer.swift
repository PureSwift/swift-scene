// What draws pixmap draw contexts: SDL's OpenGL, offscreen.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import CSDL3
import SceneCore
import SceneQuickDraw3D
import SceneSDL
import SDL3Swift

/// Draws pixmap draw contexts' frames with an OpenGL context of SDL's, in a hidden window of its own, and reads them
/// back. The context is made for the first frame drawn, starting SDL's video for it, and both go at the last
/// `Q3Exit`; SDL counts its starts, so a program that runs SDL itself keeps it running. The OpenGL context the
/// program had current, if it had one, is made current again after each frame.
///
/// It's drawn with the first OpenGL there is of OpenGL 3.3, OpenGL ES 3.0 and OpenGL ES 2.0. Hardware that has only the
/// last may be as old as ATI's R300, so there it's drawn with simple shading (`OpenGLRenderer.Shading.simple`): the
/// lights worked out at the vertices, and no shadows or anti-aliasing. `QUICKDRAW3D_OPENGL`, in the environment, names
/// the only one to try instead: `3.3`, `es3` or `es2`.
///
/// SDL's video functions are the main thread's, so pixmap draw contexts are drawn there, as a game draws.
enum Rasterizer {

    /// The backend, once a frame has needed it; only ever touched on the main thread.
    nonisolated(unsafe) private static var backend: SDLOffscreenRenderBackend?

    /// Whether SDL's video was started here, so `stop` stops it.
    nonisolated(unsafe) private static var startedVideo = false

    /// Draws a frame and reads it back, rows from the top. Fails with `.badDrawContext` when SDL's video or OpenGL
    /// can't be had, as on a machine with no display: 1.6 has no platform error.
    static func snapshot(_ frame: RecordedCommandBuffer) throws(Q3Error) -> ImageBuffer {
        let window = SDL_GL_GetCurrentWindow(), context = SDL_GL_GetCurrentContext()
        defer {
            if let window, let context { _ = SDL_GL_MakeCurrent(window, context) }
        }
        do {
            return try start().snapshot(frame)
        } catch {
            throw .badDrawContext
        }
    }

    private static func start() throws(Q3Error) -> SDLOffscreenRenderBackend {
        // A program that stopped SDL took the context with it.
        if SDL_WasInit(SDL_INIT_VIDEO) == 0 {
            backend = nil
            startedVideo = false
        }
        if let backend { return backend }
        if !startedVideo {
            do {
                try SDL.initialize(subSystems: [.video])
            } catch {
                throw .badDrawContext
            }
            startedVideo = true
        }
        for profile in profiles(named: getenv("QUICKDRAW3D_OPENGL").map { String(cString: $0) }) {
            guard let made = try? SDLOffscreenRenderBackend(profile: profile, shading: profile == .es2 ? .simple : .full) else { continue }
            backend = made
            return made
        }
        throw .badDrawContext
    }

    /// The OpenGLs to try, in order: the one named, or all of them.
    static func profiles(named name: String?) -> [SDLRenderBackend.Profile] {
        switch name {
        case "3.3": [.core]
        case "es3": [.es]
        case "es2": [.es2]
        default: [.core, .es, .es2]
        }
    }

    /// Lets go of the context, and of SDL's video if it was started here: at the last `Q3Exit`.
    static func stop() {
        backend = nil
        if startedVideo {
            SDL.quit(subSystems: [.video])
            startedVideo = false
        }
    }
}

import SDL3Swift
import CSDL3

/// SDL's video, for an app that isn't SDL's: one whose windows are its UI toolkit's, and only draws offscreen with SDL.
public enum SDLVideo {

    /// Starts it, if it isn't running, without SDL taking the app over: on a Mac it stays as it was in the Dock, and in
    /// front or behind.
    @MainActor
    public static func start() {
        guard !SDLRenderBackend.isVideoRunning else { return }
        _ = SDL_SetHint("SDL_MAC_BACKGROUND_APP", "1")
        _ = SDL_SetHint("SDL_NO_SIGNAL_HANDLERS", "1")
        // SDL expects to have started an iOS or tvOS app, and wouldn't start otherwise.
        setMainReady()
        try? SDL.initialize(subSystems: [.video])
    }
}

/// `SDL_main.h`'s, which the wrapper leaves out, as that header takes over the app's `main`.
@_silgen_name("SDL_SetMainReady") private func setMainReady()

import SDL3Swift
import CSDL3

/// Plays sound through the default device: stereo, of 32-bit floats, asked for as the device runs out, on a thread of
/// SDL's. It stops when it's released.
public final class SDLAudioOutput: @unchecked Sendable {

    /// Fills as many interleaved samples as there's room for.
    public typealias Render = @Sendable (UnsafeMutableBufferPointer<Float>) -> Void

    private final class Source {
        let render: Render
        let samples: UnsafeMutableBufferPointer<Float>

        init(_ render: @escaping Render) {
            self.render = render
            samples = .allocate(capacity: 2048)
            samples.initialize(repeating: 0)
        }

        deinit { samples.deallocate() }
    }

    private let stream: OpaquePointer
    /// Kept for the device's callback, which has only a pointer to it.
    private let source: Source

    /// Opens the device and begins; throws where there's none.
    public init(sampleRate: Int, render: @escaping Render) throws(SDLError) {
        try SDL.initialize(subSystems: [.audio])
        let source = Source(render)
        var format = SDL_AudioSpec(format: SDL_AUDIO_F32, channels: 2, freq: Int32(sampleRate))
        let stream = SDL_OpenAudioDeviceStream(SDL.defaultPlaybackAudioDevice.rawValue, &format, { userdata, stream, needed, _ in
            guard let userdata, let stream else { return }
            let source = Unmanaged<Source>.fromOpaque(userdata).takeUnretainedValue()
            // Whole frames, of two samples.
            var count = (Int(needed) / MemoryLayout<Float>.stride + 1) / 2 * 2
            while count > 0 {
                let part = min(count, source.samples.count)
                source.render(UnsafeMutableBufferPointer(rebasing: source.samples[..<part]))
                SDL_PutAudioStreamData(stream, source.samples.baseAddress, Int32(part * MemoryLayout<Float>.stride))
                count -= part
            }
        }, Unmanaged.passUnretained(source).toOpaque())
        guard let stream else {
            SDL.quit(subSystems: [.audio])
            try false.sdlThrow(type: "SDLAudioOutput")
            fatalError("SDL's false always throws")
        }
        self.stream = stream
        self.source = source
        SDL_ResumeAudioStreamDevice(stream)
    }

    deinit {
        // Waits for the callback to be done with the source.
        SDL_DestroyAudioStream(stream)
        SDL.quit(subSystems: [.audio])
    }
}

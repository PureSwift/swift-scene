import Foundation
import SceneCore

/// A sound being played. Everything that changes is kept by its mixer's lock.
final class AudioVoice: @unchecked Sendable {

    enum Source {
        case clip(AudioClip)
        /// Fills each channel with so many samples, the first for a frame; false for silence.
        case generator(channels: Int, (_ first: Double, _ count: Int, _ channels: [UnsafeMutableBufferPointer<Float>]) -> Bool)
    }

    /// How loud each of its channels is in the left and right ears, and in the reverberation.
    struct Levels: Equatable {
        var channels: [SIMD2<Float>] = []
        var reverb: Float = 0
    }

    let source: Source
    let channelCount: Int
    fileprivate let scratch: [UnsafeMutableBufferPointer<Float>]

    /// Where it is, in its own frames.
    fileprivate var position = 0.0
    fileprivate var isPlaying = false
    fileprivate var isOver = false
    fileprivate var loops = false
    /// How many of the mixer's frames it waits before it begins.
    fileprivate var delay = 0
    fileprivate var speed = 1.0
    fileprivate var wanted = Levels()
    /// What was last played with, which goes over to what's wanted without a click.
    fileprivate var levels: Levels?

    init(_ source: Source) {
        self.source = source
        switch source {
        case .clip(let clip): channelCount = clip.channels.count
        case .generator(let channels, _): channelCount = channels
        }
        scratch = (0..<channelCount).map { _ in
            let buffer = UnsafeMutableBufferPointer<Float>.allocate(capacity: AudioMixer.blockSize)
            buffer.initialize(repeating: 0)
            return buffer
        }
    }

    deinit { for buffer in scratch { buffer.deallocate() } }

    /// Fills its channels with its next samples at the mixer's rate; how many there were.
    fileprivate func fill(_ count: Int) -> Int {
        switch source {
        case .generator(_, let make):
            let sounds = make(position, count, scratch.map { UnsafeMutableBufferPointer(rebasing: $0[..<count])})
            if !sounds { for buffer in scratch { buffer.update(repeating: 0) } }
            position += Double(count)
            return count
        case .clip(let clip):
            let frames = clip.frameCount, step = clip.sampleRate / Double(AudioMixer.sampleRate) * speed
            guard frames > 0 else { isOver = true; return 0 }
            var made = 0
            while made < count {
                if position >= Double(frames) {
                    guard loops else { isOver = true; break }
                    position = position.truncatingRemainder(dividingBy: Double(frames))
                }
                let index = Int(position), along = Float(position - Double(index))
                let next = index + 1 < frames ? index + 1 : loops ? 0 : index
                for channel in 0..<channelCount {
                    let samples = clip.channels[channel]
                    scratch[channel][made] = samples[index] + (samples[next] - samples[index]) * along
                }
                position += step
                made += 1
            }
            return made
        }
    }
}

/// Adds a scene's sounds together, in stereo, with a reverberation. It's drawn from on the device's thread, and changed
/// from the main one.
final class AudioMixer: @unchecked Sendable {

    static let sampleRate = 48000
    static let blockSize = 512

    private let lock = NSLock()
    private var voices: [AudioVoice] = []
    private var reverberation: Reverberation?
    private var sends = [Float](repeating: 0, count: blockSize)

    private func locked<R>(_ body: () -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// Starts voices, or goes on with them, all at the same sample.
    func play(_ started: [AudioVoice], delay: TimeInterval = 0) {
        locked {
            for voice in started {
                if voice.isOver {
                    voice.isOver = false
                    voice.position = 0
                }
                voice.isPlaying = true
                voice.delay = Int(max(delay, 0) * Double(AudioMixer.sampleRate))
                if !voices.contains(where: { $0 === voice }) { voices.append(voice) }
            }
        }
    }

    /// Holds voices where they are, or takes them back to their beginning.
    func pause(_ paused: [AudioVoice], rewinding: Bool) {
        locked {
            for voice in paused {
                voice.isPlaying = false
                voice.levels = nil
                if rewinding {
                    voice.position = 0
                    voice.isOver = false
                }
                voices.removeAll { $0 === voice }
            }
        }
    }

    func seek(_ moved: [AudioVoice], to seconds: Double) {
        locked {
            for voice in moved {
                guard case .clip(let clip) = voice.source else { continue }
                let frame = max(seconds, 0) * clip.sampleRate
                voice.position = voice.loops && clip.frameCount > 0 ? frame.truncatingRemainder(dividingBy: Double(clip.frameCount)) : frame
                voice.isOver = false
            }
        }
    }

    func set(_ voice: AudioVoice, levels: AudioVoice.Levels, speed: Double, loops: Bool) {
        locked {
            voice.wanted = levels
            voice.speed = speed
            voice.loops = loops
        }
    }

    func isOver(_ voice: AudioVoice) -> Bool { locked { voice.isOver } }

    /// Where a voice is, in seconds of its own sound.
    func time(of voice: AudioVoice) -> Double {
        locked {
            guard case .clip(let clip) = voice.source else { return voice.position / Double(AudioMixer.sampleRate) }
            return voice.position / clip.sampleRate
        }
    }

    func set(_ decay: Reverb.Decay?) {
        locked {
            if decay != reverberation?.decay { reverberation = decay.map { Reverberation($0, sampleRate: Float(AudioMixer.sampleRate)) } }
        }
    }

    /// Fills a stereo buffer, left then right, with what comes next.
    func render(_ output: UnsafeMutableBufferPointer<Float>) {
        output.update(repeating: 0)
        locked {
            var done = 0
            let frames = output.count / 2
            while done < frames {
                let count = min(frames - done, AudioMixer.blockSize)
                render(UnsafeMutableBufferPointer(rebasing: output[done * 2..<(done + count) * 2]), count)
                done += count
            }
        }
    }

    private func render(_ output: UnsafeMutableBufferPointer<Float>, _ count: Int) {
        for index in 0..<count { sends[index] = 0 }
        for voice in voices where voice.isPlaying && !voice.isOver {
            let wait = min(voice.delay, count)
            voice.delay -= wait
            guard wait < count else { continue }
            let made = voice.fill(count - wait)
            let from = voice.levels ?? voice.wanted, to = voice.wanted
            voice.levels = to
            for channel in 0..<voice.channelCount {
                let start = channel < from.channels.count ? from.channels[channel] : .zero
                let end = channel < to.channels.count ? to.channels[channel] : .zero
                let samples = voice.scratch[channel], scale = 1 / Float(voice.channelCount)
                for index in 0..<made {
                    let along = Float(index) / Float(count), sample = samples[index]
                    let level = start + (end - start) * along
                    output[(index + wait) * 2] += sample * level.x
                    output[(index + wait) * 2 + 1] += sample * level.y
                    sends[index + wait] += sample * scale * (from.reverb + (to.reverb - from.reverb) * along)
                }
            }
        }
        reverberation?.add(sends, count, to: output)
        // Too loud is squashed rather than cut off.
        for index in 0..<count * 2 where abs(output[index]) > 0.9 {
            let over = abs(output[index]) - 0.9
            output[index] = (output[index] < 0 ? -1 : 1) * (0.9 + 0.1 * over / (over + 0.1))
        }
    }
}

/// Echoes that run into each other: eight delays, each feeding them all, losing the high sounds sooner.
private struct Reverberation {

    let decay: Reverb.Decay
    private var lines: [[Float]]
    private var places: [Int]
    private let gains: [Float]
    private let damping: [Float]
    private var held = [Float](repeating: 0, count: 8)
    private let level: Float

    init(_ decay: Reverb.Decay, sampleRate: Float) {
        self.decay = decay
        // Their lengths have no common factor, so their echoes don't fall together.
        let lengths = [1433, 1601, 1867, 2053, 2251, 2399, 2617, 2797]
        lines = lengths.map { [Float](repeating: 0, count: $0) }
        places = lengths.map { _ in 0 }
        func gain(_ length: Int, _ seconds: Float) -> Float {
            Float(pow(10, Double(-3 * Float(length) / (sampleRate * max(seconds, 0.01)))))
        }
        gains = lengths.map { gain($0, decay.seconds) }
        // A one-pole filter that leaves 1 kHz nearly alone and takes 8 kHz down to its own gain.
        damping = lengths.map { length in
            let ratio = gain(length, decay.highSeconds) / gain(length, decay.seconds)
            return min(max((1 - ratio) * 0.7, 0), 0.9)
        }
        let energy = gains.reduce(Float(0)) { $0 + $1 * $1 } / Float(gains.count)
        level = decay.level * (1 - energy).squareRoot()
    }

    mutating func add(_ input: [Float], _ count: Int, to output: UnsafeMutableBufferPointer<Float>) {
        for frame in 0..<count {
            var sum: Float = 0, left: Float = 0, right: Float = 0
            for line in 0..<8 {
                held[line] += (lines[line][places[line]] - held[line]) * (1 - damping[line])
                let echo = held[line] * gains[line]
                sum += echo
                if line % 2 == 0 { left += echo } else { right += echo }
            }
            for line in 0..<8 {
                lines[line][places[line]] = input[frame] + held[line] * gains[line] - sum / 4
                places[line] = places[line] + 1 == lines[line].count ? 0 : places[line] + 1
            }
            output[frame * 2] += left * level
            output[frame * 2 + 1] += right * level
        }
    }
}

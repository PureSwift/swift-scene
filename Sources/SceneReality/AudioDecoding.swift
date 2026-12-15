import Foundation
#if canImport(AVFAudio)
import AVFAudio
#endif

/// Sound as samples, each channel apart.
final class AudioClip: Sendable {

    let channels: [[Float]]
    let sampleRate: Double

    var frameCount: Int { channels.first?.count ?? 0 }
    var seconds: Double { Double(frameCount) / sampleRate }

    init(channels: [[Float]], sampleRate: Double) {
        self.channels = channels
        self.sampleRate = sampleRate
    }

    /// The level its samples have on average.
    var loudness: Float {
        let count = channels.count * frameCount
        guard count > 0 else { return 0 }
        return (channels.reduce(Float(0)) { $1.reduce($0) { $0 + $1 * $1 } } / Float(count)).squareRoot()
    }

    var peak: Float { channels.reduce(0) { $1.reduce($0) { max($0, abs($1)) } } }
}

/// What's wrong with a sound.
enum AudioError: Error, Equatable {
    case unreadable(String)
    case empty
    /// Sounds play in a scene.
    case notInScene
    /// Those of a group play in one scene.
    case differentScenes
    case tooManyChannels
}

/// Reads sound files: WAV and AIFF without compression everywhere, and on Apple's platforms all that Core Audio reads.
enum AudioDecoder {

    static func decode(_ data: Data) throws -> AudioClip {
        guard data.count >= 16 else { throw AudioError.unreadable("Audio data must be at least 16 bytes long") }
        var bytes = Bytes(data: [UInt8](data))
        if let clip = try wave(&bytes) ?? aiff(&bytes) { return clip }
        #if canImport(AVFAudio)
        return try coreAudio(data)
        #else
        throw AudioError.unreadable("Only WAV and AIFF files, without compression, are read here")
        #endif
    }

    private struct Bytes {
        let data: [UInt8]

        func name(_ at: Int) -> String {
            at + 4 <= data.count ? String(decoding: data[at..<at + 4], as: UTF8.self) : ""
        }

        func number(_ at: Int, _ count: Int, big: Bool) -> UInt64 {
            guard at >= 0, at + count <= data.count else { return 0 }
            return (0..<count).reduce(0) { $0 << 8 | UInt64(data[at + (big ? $1 : count - 1 - $1)]) }
        }

        /// The chunks after a file's first twelve bytes: each one's name, and where its content is.
        func chunks(big: Bool) -> [(name: String, range: Range<Int>)] {
            var found: [(String, Range<Int>)] = [], at = 12
            while at + 8 <= data.count {
                let size = Int(number(at + 4, 4, big: big)), start = at + 8
                found.append((name(at), start..<min(start + size, data.count)))
                at = start + size + size % 2
            }
            return found
        }
    }

    private enum Sample {
        case unsigned8, integer(Int), float(Int)

        var size: Int {
            switch self {
            case .unsigned8: 1
            case .integer(let size), .float(let size): size
            }
        }
    }

    private static func samples(_ bytes: Bytes, _ range: Range<Int>, _ sample: Sample, channels: Int, big: Bool) -> [[Float]] {
        let frames = range.count / (sample.size * channels)
        return (0..<channels).map { channel in
            (0..<frames).map { frame in
                let at = range.lowerBound + (frame * channels + channel) * sample.size
                let value = bytes.number(at, sample.size, big: big)
                switch sample {
                case .unsigned8: return (Float(value) - 128) / 128
                case .float(4): return Float(bitPattern: UInt32(value))
                case .float: return Float(Double(bitPattern: value))
                case .integer(let size):
                    // Up to the top, for its sign.
                    return Float(Double(Int64(bitPattern: value << UInt64(64 - size * 8))) / 9_223_372_036_854_775_808)
                }
            }
        }
    }

    private static func wave(_ bytes: inout Bytes) throws -> AudioClip? {
        guard bytes.name(0) == "RIFF", bytes.name(8) == "WAVE" else { return nil }
        let chunks = bytes.chunks(big: false)
        guard let format = chunks.first(where: { $0.name == "fmt " })?.range, format.count >= 16,
              let data = chunks.first(where: { $0.name == "data" })?.range else {
            throw AudioError.unreadable("The WAV file has no sound")
        }
        func number(_ at: Int, _ count: Int) -> Int { Int(bytes.number(format.lowerBound + at, count, big: false)) }
        var kind = number(0, 2)
        // An extensible format says what it is further on.
        if kind == 0xFFFE, format.count >= 26 { kind = number(24, 2) }
        let channels = number(2, 2), rate = number(4, 4), bits = number(14, 2)
        let sample: Sample
        switch (kind, bits) {
        case (1, 8): sample = .unsigned8
        case (1, 16), (1, 24), (1, 32): sample = .integer(bits / 8)
        case (3, 32), (3, 64): sample = .float(bits / 8)
        default: return nil
        }
        guard channels > 0, rate > 0 else { throw AudioError.unreadable("The WAV file's format is wrong") }
        return AudioClip(channels: samples(bytes, data, sample, channels: channels, big: false), sampleRate: Double(rate))
    }

    private static func aiff(_ bytes: inout Bytes) throws -> AudioClip? {
        guard bytes.name(0) == "FORM", bytes.name(8) == "AIFF" || bytes.name(8) == "AIFC" else { return nil }
        let chunks = bytes.chunks(big: true)
        guard let format = chunks.first(where: { $0.name == "COMM" })?.range, format.count >= 18,
              let data = chunks.first(where: { $0.name == "SSND" })?.range, data.count >= 8 else {
            throw AudioError.unreadable("The AIFF file has no sound")
        }
        let channels = Int(bytes.number(format.lowerBound, 2, big: true)), bits = Int(bytes.number(format.lowerBound + 6, 2, big: true))
        // The rate's an 80-bit float.
        let exponent = Int(bytes.number(format.lowerBound + 8, 2, big: true) & 0x7FFF)
        let rate = Double(bytes.number(format.lowerBound + 10, 8, big: true)) * pow(2, Double(exponent - 16383 - 63))
        var sample = Sample.integer((bits + 7) / 8), big = true
        if bytes.name(8) == "AIFC", format.count >= 22 {
            switch bytes.name(format.lowerBound + 18) {
            case "NONE", "twos": break
            case "sowt": big = false
            case "fl32", "FL32": sample = .float(4)
            case "fl64", "FL64": sample = .float(8)
            default: return nil
            }
        }
        guard channels > 0, rate > 0, rate.isFinite, (1...8).contains(sample.size) else {
            throw AudioError.unreadable("The AIFF file's format is wrong")
        }
        let start = data.lowerBound + 8 + Int(bytes.number(data.lowerBound, 4, big: true))
        return AudioClip(channels: samples(bytes, min(start, data.upperBound)..<data.upperBound, sample, channels: channels, big: big),
                         sampleRate: rate)
    }

    #if canImport(AVFAudio)
    private static func coreAudio(_ data: Data) throws -> AudioClip {
        // It reads from files.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let file = try AVAudioFile(forReading: url)
            guard file.length > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
                throw AudioError.empty
            }
            try file.read(into: buffer)
            return try clip(of: buffer)
        } catch let error as AudioError {
            throw error
        } catch {
            throw AudioError.unreadable(error.localizedDescription)
        }
    }
    #endif

    static func clip(of buffer: AVAudioBuffer) throws -> AudioClip {
        guard var pcm = buffer as? AVAudioPCMBuffer else { throw AudioError.unreadable("The buffer's compressed") }
        #if canImport(AVFAudio)
        if pcm.floatChannelData == nil || pcm.format.isInterleaved {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: pcm.format.sampleRate, channels: pcm.format.channelCount),
                  let converter = AVAudioConverter(from: pcm.format, to: format),
                  let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: pcm.frameLength) else {
                throw AudioError.unreadable("The buffer's format can't be read")
            }
            try converter.convert(to: made, from: pcm)
            pcm = made
        }
        #endif
        guard let data = pcm.floatChannelData else { throw AudioError.unreadable("The buffer has no samples") }
        return AudioClip(channels: (0..<Int(pcm.format.channelCount)).map {
            Array(UnsafeBufferPointer(start: data[$0], count: Int(pcm.frameLength)))
        }, sampleRate: pcm.format.sampleRate)
    }
}

// Where there's no AVFAudio, its names for what RealityKit's sounds are made from.
#if !canImport(AVFAudio)
/// A layout's number, and in its low half how many channels it has.
public typealias AudioChannelLayoutTag = UInt32

public let kAudioChannelLayoutTag_Mono: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_Stereo: AudioChannelLayoutTag = (101 << 16) | 2

public typealias AVAudioFrameCount = UInt32
public typealias AVAudioChannelCount = UInt32
public typealias OSStatus = Int32

/// When a generator's sound is for, in frames since it began.
public struct AudioTimeStamp {
    public var mSampleTime: Double

    public init(mSampleTime: Double = 0) {
        self.mSampleTime = mSampleTime
    }
}

/// One channel's samples, each a `Float`.
public struct AudioBuffer {
    public var mNumberChannels: UInt32
    public var mDataByteSize: UInt32
    public var mData: UnsafeMutableRawPointer?

    public init(mNumberChannels: UInt32, mDataByteSize: UInt32, mData: UnsafeMutableRawPointer?) {
        self.mNumberChannels = mNumberChannels
        self.mDataByteSize = mDataByteSize
        self.mData = mData
    }
}

/// A generator's channels, for `UnsafeMutableAudioBufferListPointer` to go through.
public struct AudioBufferList {
    public var mNumberBuffers: UInt32
    var buffers: UnsafeMutablePointer<AudioBuffer>
}

public struct UnsafeMutableAudioBufferListPointer: RandomAccessCollection, MutableCollection {

    public let unsafeMutablePointer: UnsafeMutablePointer<AudioBufferList>

    public init(_ pointer: UnsafeMutablePointer<AudioBufferList>) {
        unsafeMutablePointer = pointer
    }

    public var startIndex: Int { 0 }
    public var endIndex: Int { Int(unsafeMutablePointer.pointee.mNumberBuffers) }

    public subscript(index: Int) -> AudioBuffer {
        get { unsafeMutablePointer.pointee.buffers[index] }
        nonmutating set { unsafeMutablePointer.pointee.buffers[index] = newValue }
    }
}

/// How a buffer's samples are: floats, each channel apart.
public final class AVAudioFormat: @unchecked Sendable {
    public let sampleRate: Double
    public let channelCount: AVAudioChannelCount

    public init?(standardFormatWithSampleRate sampleRate: Double, channels: AVAudioChannelCount) {
        guard sampleRate > 0, channels > 0 else { return nil }
        self.sampleRate = sampleRate
        channelCount = channels
    }
}

public class AVAudioBuffer {
    public let format: AVAudioFormat

    init(format: AVAudioFormat) {
        self.format = format
    }
}

/// Samples to play, filled in through `floatChannelData`.
public final class AVAudioPCMBuffer: AVAudioBuffer {
    public let frameCapacity: AVAudioFrameCount

    /// How many of its frames there are; none to begin with.
    public var frameLength: AVAudioFrameCount = 0

    private let channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>

    public init?(pcmFormat format: AVAudioFormat, frameCapacity: AVAudioFrameCount) {
        self.frameCapacity = frameCapacity
        channels = .allocate(capacity: Int(format.channelCount))
        for index in 0..<Int(format.channelCount) {
            let samples = UnsafeMutablePointer<Float>.allocate(capacity: max(Int(frameCapacity), 1))
            samples.initialize(repeating: 0, count: max(Int(frameCapacity), 1))
            (channels + index).initialize(to: samples)
        }
        super.init(format: format)
    }

    deinit {
        for index in 0..<Int(format.channelCount) { channels[index].deallocate() }
        channels.deallocate()
    }

    public var floatChannelData: UnsafePointer<UnsafeMutablePointer<Float>>? { UnsafePointer(channels) }
}
#endif

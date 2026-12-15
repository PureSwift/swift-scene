import Foundation
import SceneCore
#if canImport(AVFAudio)
import AVFAudio
#endif

/// How an entity's sounds come from where it is, as RealityKit's `SpatialAudioComponent`.
public struct SpatialAudioComponent: Component, Equatable, Hashable, Codable, Sendable {

    /// The level of it all.
    public var gain: Audio.Decibel

    /// The level of what's heard straight from it.
    public var directLevel: Audio.Decibel

    /// The level of what it gives the scene's reverberation.
    public var reverbLevel: Audio.Decibel

    public var directivity: Audio.Directivity
    public var distanceAttenuation: Audio.DistanceAttenuation

    public init(gain: Audio.Decibel = .zero, directLevel: Audio.Decibel = .zero, reverbLevel: Audio.Decibel = .zero,
                directivity: Audio.Directivity = .beam(focus: .zero)) {
        self.init(gain: gain, directLevel: directLevel, reverbLevel: reverbLevel, directivity: directivity, distanceAttenuation: .default)
    }

    public init(gain: Audio.Decibel = .zero, directLevel: Audio.Decibel = .zero, reverbLevel: Audio.Decibel = .zero,
                directivity: Audio.Directivity = .beam(focus: .zero), distanceAttenuation: Audio.DistanceAttenuation) {
        self.gain = gain
        self.directLevel = directLevel
        self.reverbLevel = reverbLevel
        self.directivity = directivity
        self.distanceAttenuation = distanceAttenuation
    }
}

/// How an entity's sounds come from around the listener, as RealityKit's `AmbientAudioComponent`: each channel from its
/// direction, turned as the entity is, however far it is.
public struct AmbientAudioComponent: Component, Equatable, Hashable, Codable, Sendable {

    public var gain: Audio.Decibel

    public init(gain: Audio.Decibel = .zero) {
        self.gain = gain
    }
}

/// How an entity's sounds go straight to the speakers, as RealityKit's `ChannelAudioComponent`.
public struct ChannelAudioComponent: Component, Equatable, Hashable, Codable, Sendable {

    public var gain: Audio.Decibel

    public init(gain: Audio.Decibel = .zero) {
        self.gain = gain
    }
}

/// Sounds changed together, as RealityKit's `AudioMixGroup`: those whose resources name it, on the entity it's set on
/// and those below.
public struct AudioMixGroup: Equatable, Hashable, Sendable {

    public let name: String

    /// Setting it changes it at once.
    public var gain: Audio.Decibel {
        get { level }
        set {
            level = newValue
            fadeDuration = 0
        }
    }

    private var level: Audio.Decibel = 0
    /// How long its sounds take to come to its gain.
    private(set) var fadeDuration: TimeInterval = 0

    /// What its sounds' own speeds are multiplied by.
    public var speed: Double = 1
    public var isMuted = false

    public init(name: String) {
        self.name = name
    }

    /// Goes to a gain over a time, from when the component's set.
    public mutating func fade(to gain: Audio.Decibel, duration: TimeInterval) {
        level = gain
        fadeDuration = duration
    }
}

/// An entity's groups of sounds, as RealityKit's `AudioMixGroupsComponent`.
public struct AudioMixGroupsComponent: Component, Hashable, Sendable {

    private var groups: [String: AudioMixGroup]

    /// Of groups with one name the first's kept.
    public init(mixGroups: [AudioMixGroup] = []) {
        groups = Dictionary(mixGroups.map { ($0.name, $0) }) { first, _ in first }
    }

    public mutating func set(_ mixGroup: AudioMixGroup) {
        groups[mixGroup.name] = mixGroup
    }

    public mutating func remove(named name: String) {
        groups[name] = nil
    }

    public func mixGroup(named name: String) -> AudioMixGroup? { groups[name] }
}

/// How a generator's sound is, as RealityKit's `AudioGeneratorConfiguration`.
public struct AudioGeneratorConfiguration: Sendable {

    /// How many channels it has, in the low half.
    public var layoutTag: AudioChannelLayoutTag
    public var mixGroupName: String?

    public init(layoutTag: AudioChannelLayoutTag = kAudioChannelLayoutTag_Mono, mixGroupName: String? = nil) {
        self.layoutTag = layoutTag
        self.mixGroupName = mixGroupName
    }
}

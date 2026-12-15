import Foundation
import SceneCore
#if canImport(AVFAudio)
import AVFAudio
#endif

/// A sound to play, as RealityKit's `AudioResource`.
public class AudioResource: Resource, Equatable, @unchecked Sendable {

    /// How a sound's heard, where the entity has no component to say.
    public enum InputMode: Hashable, Sendable {
        /// Its channels as they are.
        case nonSpatial
        /// From where the entity is.
        case spatial
        /// From around the listener, its channels each from its direction.
        case ambient
    }

    /// How a sound is brought to a level.
    public struct Normalization: Equatable, Hashable, Sendable {
        /// Quiet sounds made as loud as others. RealityKit does it as they play; here it's once for the whole.
        public static let dynamic = Normalization()
    }

    /// How loud a sound is to be, as sound pressure.
    public struct Calibration: Equatable, Hashable, Sendable {

        enum Kind: Hashable, Sendable { case relative, absolute }

        let kind: Kind
        let level: Audio.Decibel

        /// Louder by so much.
        public static func relative(dBSPL: Audio.Decibel) -> Calibration { Calibration(kind: .relative, level: dBSPL) }

        /// As loud as this a metre away. A device's own loudness isn't known here, so the loudest it can be is taken
        /// for 100 decibels.
        public static func absolute(dBSPL: Audio.Decibel) -> Calibration { Calibration(kind: .absolute, level: dBSPL) }
    }

    @MainActor public internal(set) var inputMode: InputMode

    @MainActor
    init(inputMode: InputMode) {
        self.inputMode = inputMode
    }

    /// What's played, which for a group differs each time.
    @MainActor
    func choose() -> Playable? { nil }

    struct Playable {
        let clip: AudioClip
        var loops = false
        var startsAnywhere = false
        var normalization: Normalization?
        var calibration: Calibration?
        var mixGroupName: String?

        /// What its samples are multiplied by for its normalization and calibration.
        var level: Float {
            let loudness = clip.loudness
            guard loudness > 0 else { return 1 }
            var level: Float = 1
            // Twenty decibels below the loudest there can be, but never so that a sample's beyond it.
            if normalization != nil { level = min(0.1 / loudness, 1 / max(clip.peak, 1e-6)) }
            switch calibration?.kind {
            case .relative: level *= amplitude(calibration!.level)
            case .absolute: level = amplitude(calibration!.level - 100) / loudness
            case nil: break
            }
            return level
        }
    }

    public static func == (lhs: AudioResource, rhs: AudioResource) -> Bool { lhs === rhs }
}

/// A sound from a file, as RealityKit's `AudioFileResource`: WAV or AIFF without compression, and on Apple's platforms
/// whatever Core Audio reads.
public class AudioFileResource: AudioResource, Hashable, @unchecked Sendable {

    /// Kept: a sound's read whole either way.
    public enum LoadingStrategy: String, Hashable, Codable, Sendable {
        case stream
        case preload
    }

    public struct Configuration: Equatable, Hashable, Sendable {
        public var loadingStrategy: LoadingStrategy
        public var shouldLoop: Bool

        /// Whether it begins anywhere in the sound.
        public var shouldRandomizeStartTime: Bool
        public var normalization: AudioResource.Normalization?
        public var calibration: AudioResource.Calibration?

        /// The group of an `AudioMixGroupsComponent` above the entity that it's mixed with.
        public var mixGroupName: String?

        public init(loadingStrategy: LoadingStrategy = .preload, shouldLoop: Bool = false, shouldRandomizeStartTime: Bool = false,
                    normalization: AudioResource.Normalization? = nil, calibration: AudioResource.Calibration? = nil,
                    mixGroupName: String? = nil) {
            self.loadingStrategy = loadingStrategy
            self.shouldLoop = shouldLoop
            self.shouldRandomizeStartTime = shouldRandomizeStartTime
            self.normalization = normalization
            self.calibration = calibration
            self.mixGroupName = mixGroupName
        }
    }

    @MainActor public let name: String
    @MainActor public let configuration: Configuration
    @MainActor public var loadingStrategy: LoadingStrategy { configuration.loadingStrategy }
    @MainActor public var shouldLoop: Bool { configuration.shouldLoop }

    @MainActor public var duration: Duration { .seconds(clip.seconds) }

    let clip: AudioClip

    @MainActor
    init(_ clip: AudioClip, name: String, configuration: Configuration, inputMode: InputMode = .spatial) {
        self.clip = clip
        self.name = name
        self.configuration = configuration
        super.init(inputMode: inputMode)
    }

    @MainActor
    override func choose() -> Playable? {
        Playable(clip: clip, loops: configuration.shouldLoop, startsAnywhere: configuration.shouldRandomizeStartTime,
                 normalization: configuration.normalization, calibration: configuration.calibration, mixGroupName: configuration.mixGroupName)
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    // MARK: Loading

    nonisolated private static func clip(at url: URL) throws -> AudioClip {
        guard let data = try? Data(contentsOf: url) else { throw RealityKitError.resourceNotFound(url.lastPathComponent) }
        return try AudioDecoder.decode(data)
    }

    /// A bundle's file, with or without its extension.
    nonisolated private static func url(named name: String, in bundle: Bundle?) throws -> URL {
        let bundle = bundle ?? .main, file = name as NSString
        if !file.pathExtension.isEmpty,
           let url = bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension) { return url }
        for ext in ["wav", "aiff", "aif", "caf", "m4a", "mp3"] {
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        throw RealityKitError.resourceNotFound(name)
    }

    @MainActor
    public convenience init(named name: String, in bundle: Bundle? = nil, configuration: Configuration = .init()) async throws {
        try self.init(Self.clip(at: Self.url(named: name, in: bundle)), name: name, configuration: configuration)
    }

    /// A sound a USD file or package in a bundle keeps, by its prim's path or its file's name.
    @MainActor
    public convenience init(named name: String, from scene: String, in bundle: Bundle? = nil) async throws {
        try self.init(Self.sound(named: name, from: scene, in: bundle), name: name, configuration: .init())
    }

    @MainActor
    public convenience init(contentsOf url: URL, withName resourceName: String? = nil, configuration: Configuration = .init()) async throws {
        try self.init(Self.clip(at: url), name: resourceName ?? url.lastPathComponent, configuration: configuration)
    }

    @MainActor
    public convenience init(from data: Data, configuration: Configuration = .init()) async throws {
        try self.init(AudioDecoder.decode(data), name: "", configuration: configuration)
    }

    @MainActor
    public static func load(contentsOf url: URL, withName name: String? = nil, configuration: Configuration = .init()) throws -> AudioFileResource {
        try AudioFileResource(clip(at: url), name: name ?? url.lastPathComponent, configuration: configuration)
    }

    @MainActor
    public static func load(named name: String, in bundle: Bundle? = nil, configuration: Configuration = .init()) throws -> AudioFileResource {
        try AudioFileResource(clip(at: url(named: name, in: bundle)), name: name, configuration: configuration)
    }

    @MainActor
    public static func load(named name: String, from scene: String, in bundle: Bundle? = nil) throws -> AudioFileResource {
        try AudioFileResource(sound(named: name, from: scene, in: bundle), name: name, configuration: .init())
    }

    @MainActor @_disfavoredOverload
    public static func load(named name: String, in bundle: Bundle? = nil, inputMode: AudioResource.InputMode = .spatial,
                            loadingStrategy: LoadingStrategy = .preload, shouldLoop: Bool = false) throws -> AudioFileResource {
        try AudioFileResource(clip(at: url(named: name, in: bundle)), name: name,
                              configuration: .init(loadingStrategy: loadingStrategy, shouldLoop: shouldLoop), inputMode: inputMode)
    }

    @MainActor @_disfavoredOverload
    public static func load(contentsOf url: URL, withName resourceName: String? = nil, inputMode: AudioResource.InputMode = .spatial,
                            loadingStrategy: LoadingStrategy = .preload, shouldLoop: Bool = false) throws -> AudioFileResource {
        try AudioFileResource(clip(at: url), name: resourceName ?? url.lastPathComponent,
                              configuration: .init(loadingStrategy: loadingStrategy, shouldLoop: shouldLoop), inputMode: inputMode)
    }

    /// The sound beside a bundle's scene file of the name its path ends with.
    nonisolated static func sound(named name: String, from scene: String, in bundle: Bundle?) throws -> AudioClip {
        let file = try Entity.url(named: scene, in: bundle)
        let last = name.split(separator: "/").last.map(String.init) ?? name
        let folder = file.deletingLastPathComponent()
        // A prim's name has underscores where a file's has what prims' names can't.
        let found = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first { url in
            url.lastPathComponent == last || url.lastPathComponent.replacingOccurrences(of: ".", with: "_") == last
                || url.deletingPathExtension().lastPathComponent == last && ["wav", "aiff", "aif", "caf", "m4a", "mp3"].contains(url.pathExtension.lowercased())
        }
        guard let found else { throw RealityKitError.resourceNotFound(name) }
        return try clip(at: found)
    }
}

/// A sound from samples, as RealityKit's `AudioBufferResource`.
public class AudioBufferResource: AudioResource, Hashable, @unchecked Sendable {

    public struct Configuration: Equatable, Hashable, Sendable {
        public var shouldLoop: Bool
        public var shouldRandomizeStartTime: Bool
        public var normalization: AudioResource.Normalization?
        public var calibration: AudioResource.Calibration?
        public var mixGroupName: String?

        public init(shouldLoop: Bool = false, shouldRandomizeStartTime: Bool = false, normalization: AudioResource.Normalization? = nil,
                    calibration: AudioResource.Calibration? = nil, mixGroupName: String? = nil) {
            self.shouldLoop = shouldLoop
            self.shouldRandomizeStartTime = shouldRandomizeStartTime
            self.normalization = normalization
            self.calibration = calibration
            self.mixGroupName = mixGroupName
        }
    }

    @MainActor public let configuration: Configuration
    @MainActor public var shouldLoop: Bool { configuration.shouldLoop }
    @MainActor public var duration: Duration { .seconds(clip.seconds) }

    let clip: AudioClip

    /// Copies the buffer's samples.
    @MainActor
    public init(buffer: AVAudioBuffer, configuration: Configuration = .init()) throws {
        clip = try AudioDecoder.clip(of: buffer)
        self.configuration = configuration
        super.init(inputMode: .spatial)
    }

    @MainActor
    public init(buffer: AVAudioBuffer, inputMode: AudioResource.InputMode = .spatial, shouldLoop: Bool = false) throws {
        clip = try AudioDecoder.clip(of: buffer)
        configuration = .init(shouldLoop: shouldLoop)
        super.init(inputMode: inputMode)
    }

    @MainActor
    override func choose() -> Playable? {
        Playable(clip: clip, loops: configuration.shouldLoop, startsAnywhere: configuration.shouldRandomizeStartTime,
                 normalization: configuration.normalization, calibration: configuration.calibration, mixGroupName: configuration.mixGroupName)
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// Several sounds, one of which is played each time, as RealityKit's `AudioFileGroupResource`: any but the last.
public class AudioFileGroupResource: AudioResource, Hashable, @unchecked Sendable {

    @MainActor public let resources: [AudioFileResource]
    @MainActor private var last: Int?

    @MainActor @_disfavoredOverload
    public init(_ resources: [AudioFileResource]) throws {
        guard let first = resources.first else { throw AudioError.empty }
        self.resources = resources
        super.init(inputMode: first.inputMode)
    }

    /// The sounds beside a scene's file whose names begin with the group's.
    @MainActor
    public convenience init(named name: String, from scene: String, in bundle: Bundle) async throws {
        try self.init(Self.sounds(named: name, from: scene, in: bundle))
    }

    @MainActor
    public static func load(named name: String, from scene: String, in bundle: Bundle? = nil) throws -> AudioFileGroupResource {
        try AudioFileGroupResource(sounds(named: name, from: scene, in: bundle))
    }

    @MainActor
    private static func sounds(named name: String, from scene: String, in bundle: Bundle?) throws -> [AudioFileResource] {
        let folder = try Entity.url(named: scene, in: bundle).deletingLastPathComponent()
        let last = name.split(separator: "/").last.map(String.init) ?? name
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(last) && ["wav", "aiff", "aif", "caf", "m4a", "mp3"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw RealityKitError.resourceNotFound(name) }
        return try files.map { try AudioFileResource.load(contentsOf: $0) }
    }

    @MainActor
    override func choose() -> Playable? {
        var index = Int.random(in: resources.indices)
        if resources.count > 1, index == last { index = (index + 1) % resources.count }
        last = index
        return resources[index].choose()
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// An entity's sounds by name, as RealityKit's `AudioLibraryComponent`.
public struct AudioLibraryComponent: Component, ExpressibleByDictionaryLiteral {
    public typealias Key = String
    public typealias Value = AudioResource

    public var resources: [String: AudioResource]

    public init(resources: [String: AudioResource] = [:]) {
        self.resources = resources
    }

    public init(dictionaryLiteral elements: (String, AudioResource)...) {
        resources = Dictionary(elements) { $1 }
    }
}

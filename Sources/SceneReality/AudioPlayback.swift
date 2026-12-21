import Foundation
import SceneCore
#if canImport(SceneSDL)
import SceneSDL
#endif
#if canImport(AVFAudio)
import AVFAudio
import CoreAudio
#endif

/// A level that goes over to another in a time.
struct FadingLevel {
    private(set) var target: Audio.Decibel = 0
    private(set) var now: Float = 1
    private var left: TimeInterval = 0

    init(_ level: Audio.Decibel = 0) {
        target = level
        now = amplitude(level)
    }

    mutating func go(to level: Audio.Decibel, over duration: TimeInterval) {
        target = level
        left = duration
        if duration <= 0 { now = amplitude(level) }
    }

    mutating func advance(by time: TimeInterval) {
        guard left > 0 else { return }
        now += (amplitude(target) - now) * Float(min(time / left, 1))
        left = max(left - time, 0)
    }
}

/// One sound on one entity, as its scene mixes it.
@MainActor
final class SceneSound {

    weak var entity: Entity?
    let voice: AudioVoice
    let inputMode: AudioResource.InputMode
    let level: Float
    let loops: Bool
    let mixGroupName: String?
    var gain = FadingLevel()
    var groupGain: FadingLevel?
    var speed = 1.0
    var reverbSend: Audio.Decibel = 0
    var isPlaying = false
    /// Called when it comes to its own end.
    var ended: () -> Void = {}

    init(entity: Entity, voice: AudioVoice, inputMode: AudioResource.InputMode, level: Float, loops: Bool, mixGroupName: String?) {
        self.entity = entity
        self.voice = voice
        self.inputMode = inputMode
        self.level = level
        self.loops = loops
        self.mixGroupName = mixGroupName
    }
}

/// A scene's sounds, and what they're heard through.
@MainActor
final class SceneAudio {

    enum Output {
        /// The default device; without one, time still passes in the sounds.
        case device
        /// Nothing: whoever asked for it takes the samples from the mixer.
        case none
    }

    let mixer = AudioMixer()
    var output = Output.device
    #if canImport(SceneSDL)
    private var device: SDLAudioOutput?
    #else
    /// Without SDL there is no device, so the mixer runs as time passes.
    private let device: Never? = nil
    #endif
    private var triedDevice = false
    private(set) var sounds: [SceneSound] = []
    /// Where it's heard from; the view's camera without one.
    weak var listener: Entity?

    private func openDevice() {
        guard case .device = output, !triedDevice else { return }
        triedDevice = true
        #if canImport(SceneSDL)
        device = try? SDLAudioOutput(sampleRate: AudioMixer.sampleRate) { [mixer] in mixer.render($0) }
        #endif
    }

    func play(_ started: [SceneSound], in scene: Scene, delay: TimeInterval = 0) {
        openDevice()
        for sound in started {
            sound.isPlaying = true
            if !sounds.contains(where: { $0 === sound }) { sounds.append(sound) }
        }
        place(started, in: scene)
        mixer.play(started.map(\.voice), delay: delay)
    }

    func pause(_ paused: [SceneSound], rewinding: Bool = false) {
        for sound in paused { sound.isPlaying = false }
        mixer.pause(paused.map(\.voice), rewinding: rewinding)
        sounds.removeAll { sound in paused.contains { $0 === sound } }
    }

    func stop(on entity: Entity) {
        pause(sounds.filter { $0.entity === entity }, rewinding: true)
    }

    /// Moves fades on, places what's heard, and tells of what's ended.
    func update(_ scene: Scene, by deltaTime: TimeInterval) {
        guard !sounds.isEmpty else { return }
        for sound in sounds { sound.gain.advance(by: deltaTime) }
        for sound in sounds { sound.groupGain?.advance(by: deltaTime) }
        pause(sounds.filter { $0.entity == nil }, rewinding: true)
        place(sounds, in: scene)
        if case .device = output, device == nil, deltaTime > 0 {
            withUnsafeTemporaryAllocation(of: Float.self, capacity: min(Int(deltaTime * Double(AudioMixer.sampleRate)), 480_000) * 2) { buffer in
                buffer.initialize(repeating: 0)
                mixer.render(buffer)
            }
        }
        let ended = sounds.filter { mixer.isOver($0.voice) }
        guard !ended.isEmpty else { return }
        pause(ended, rewinding: true)
        for sound in ended { sound.ended() }
    }

    // MARK: Placing

    private func place(_ placed: [SceneSound], in scene: Scene) {
        let reverb = scene.performQuery(EntityQuery(where: .has(ReverbComponent.self))).first { $0.isEnabledInHierarchy }
        mixer.set(reverb?.components[ReverbComponent.self]?.reverb.decay ?? scene.viewReverb?.decay)
        let ear = listener.map { Transform(matrix: $0.worldMatrix) }
            ?? RealityFrameEncoder(scene: scene, environment: ARView.Environment(), time: 0).cameraPlacement
        for sound in placed {
            guard let entity = sound.entity else { continue }
            var level = sound.level * sound.gain.now, speed = sound.speed
            if let name = sound.mixGroupName, let group = SceneAudio.group(named: name, above: entity) {
                if sound.groupGain == nil { sound.groupGain = FadingLevel(group.gain) }
                if sound.groupGain?.target != group.gain { sound.groupGain?.go(to: group.gain, over: group.fadeDuration) }
                level *= group.isMuted ? 0 : sound.groupGain?.now ?? 1
                speed *= group.speed
            }
            var levels = SceneAudio.levels(of: sound, on: entity, heardFrom: ear)
            levels.channels = levels.channels.map { $0 * level }
            levels.reverb *= level * amplitude(sound.reverbSend)
            mixer.set(sound.voice, levels: levels, speed: speed, loops: sound.loops)
        }
    }

    private static func group(named name: String, above entity: Entity) -> AudioMixGroup? {
        var at: Entity? = entity
        while let here = at {
            if let group = here.components[AudioMixGroupsComponent.self]?.mixGroup(named: name) { return group }
            at = here.parent
        }
        return nil
    }

    /// How an entity's components, or without them the sound's own mode, have each channel heard.
    static func levels(of sound: SceneSound, on entity: Entity, heardFrom ear: Transform) -> AudioVoice.Levels {
        let count = sound.voice.channelCount
        if let component = entity.components[SpatialAudioComponent.self] { return spatial(component, count, entity, ear) }
        if let component = entity.components[AmbientAudioComponent.self] { return ambient(component.gain, count, entity, ear) }
        if let component = entity.components[ChannelAudioComponent.self] { return channels(component.gain, count) }
        switch sound.inputMode {
        case .spatial: return spatial(SpatialAudioComponent(), count, entity, ear)
        case .ambient: return ambient(0, count, entity, ear)
        case .nonSpatial: return channels(0, count)
        }
    }

    /// Left and right for a direction in the listener's space, of the same power all round.
    private static func ears(_ direction: SIMD3<Float>) -> SIMD2<Float> {
        let angle = Double(min(max(direction.x, -1), 1) + 1) * .pi / 4
        return SIMD2(Float(cos(angle)), Float(sin(angle)))
    }

    private static func spatial(_ component: SpatialAudioComponent, _ count: Int, _ entity: Entity, _ ear: Transform) -> AudioVoice.Levels {
        let place = Transform(matrix: entity.worldMatrix), away = place.translation - ear.translation, distance = away.length
        // Within a hand's breadth it's in the middle of the head.
        let direction = ear.rotation.inverse.act(away) / max(distance, 0.1)
        var fading: Float = 1
        if case .rolloff(let factor) = component.distanceAttenuation { fading = Float(pow(Double(max(distance, 1)), -factor)) }
        var facing: Float = 1
        if case .beam(let focus) = component.directivity, distance > 0 {
            let focus = Float(min(max(focus, 0), 1)), toward = (1 - (place.rotation.act(SIMD3(0, 0, -1)).dot(away / distance))) / 2
            facing = 1 - focus + focus * Float(pow(Double(max(toward, 0)), Double(1 + 3 * focus)))
        }
        let level = amplitude(component.gain) * fading
        let each = ears(direction) * level * facing * amplitude(component.directLevel) / Float(max(count, 1))
        return .init(channels: [SIMD2<Float>](repeating: each, count: count), reverb: level * amplitude(component.reverbLevel))
    }

    private static func ambient(_ gain: Audio.Decibel, _ count: Int, _ entity: Entity, _ ear: Transform) -> AudioVoice.Levels {
        let turn = ear.rotation.inverse * Transform(matrix: entity.worldMatrix).rotation
        return .init(channels: directions(count).map { angle in
            guard let angle else { return SIMD2(repeating: 0.5) * amplitude(gain) }
            return ears(turn.act(SIMD3(Float(sin(angle)), 0, Float(-cos(angle))))) * amplitude(gain)
        })
    }

    private static func channels(_ gain: Audio.Decibel, _ count: Int) -> AudioVoice.Levels {
        .init(channels: directions(count).map { angle in
            guard let angle else { return SIMD2(repeating: 0.5) * amplitude(gain) }
            // A stereo sound's channels are the speakers.
            if count == 2 { return (angle < 0 ? SIMD2(1, 0) : SIMD2(0, 1)) * amplitude(gain) }
            return ears(SIMD3(Float(sin(angle)), 0, 0)) * amplitude(gain)
        })
    }

    /// Where each channel's speaker is, clockwise from the front; nil for the low one, which is everywhere.
    private static func directions(_ count: Int) -> [Double?] {
        func degrees(_ angles: Double?...) -> [Double?] { angles.map { $0.map { $0 * .pi / 180 } } }
        switch count {
        case 1: return degrees(0)
        case 2: return degrees(-30, 30)
        case 4: return degrees(-45, 45, -135, 135)
        case 6: return degrees(-30, 30, 0, nil, -110, 110)
        case 8: return degrees(-30, 30, 0, nil, -90, 90, -150, 150)
        default: return (0..<count).map { Double($0) / Double(count) * 2 * .pi }
        }
    }
}

// MARK: - Controllers

/// A sound on an entity, as RealityKit's `AudioPlaybackController`. It's heard while the entity's in a scene.
public class AudioPlaybackController: Identifiable, @unchecked Sendable {

    public typealias ID = UInt64
    public typealias Decibel = Double

    @MainActor public private(set) weak var entity: Entity?
    @MainActor public let resource: AudioResource

    @MainActor let sound: SceneSound?

    /// Called when the sound comes to its end, rather than when it's stopped.
    @MainActor public var completionHandler: (() -> Void)?

    @MainActor
    init(_ resource: AudioResource, on entity: Entity) {
        self.resource = resource
        self.entity = entity
        guard let playable = resource.choose() else {
            sound = nil
            return
        }
        let voice = AudioVoice(.clip(playable.clip))
        let made = SceneSound(entity: entity, voice: voice, inputMode: resource.inputMode, level: playable.level, loops: playable.loops,
                              mixGroupName: playable.mixGroupName)
        sound = made
        startsAt = playable.startsAnywhere ? Double.random(in: 0..<1) * playable.clip.seconds : 0
        made.ended = { [weak self] in
            // Held by the sound while it plays.
            guard let self else { return }
            self.held = nil
            self.entity?.scene?.post(AudioEvents.PlaybackCompleted(playbackController: self))
            self.completionHandler?()
        }
    }

    @MainActor private var startsAt = 0.0
    @MainActor private var hasStarted = false
    /// Itself, while it plays, so it needn't be kept.
    @MainActor private var held: AudioPlaybackController?

    public nonisolated var id: UInt64 { UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue)) }

    /// How fast, between a quarter and four times; its pitch goes with it.
    @MainActor public var speed: Double {
        get { sound?.speed ?? 1 }
        set { sound?.speed = min(max(newValue, 0.25), 4) }
    }

    /// Setting it ends a fade.
    @MainActor public var gain: Decibel {
        get { sound?.gain.target ?? 0 }
        set { sound?.gain.go(to: newValue, over: 0) }
    }

    @MainActor
    public func fade(to newValue: Decibel, duration: TimeInterval) {
        sound?.gain.go(to: newValue, over: duration)
    }

    /// The level of what it gives the scene's reverberation, beside its entity's.
    @MainActor public var reverbSendLevel: Decibel {
        get { sound?.reverbSend ?? 0 }
        set { sound?.reverbSend = newValue }
    }

    @MainActor public var isPlaying: Bool { sound?.isPlaying ?? false }

    /// Goes on from where it was paused, or from its beginning.
    @MainActor
    public func play() { AudioPlaybackController.play([self], delay: 0) }

    @MainActor
    static func play(_ controllers: [AudioPlaybackController], delay: TimeInterval) {
        guard let scene = controllers.first?.entity?.scene else { return }
        let ready = controllers.filter { $0.sound != nil && $0.entity?.scene === scene && !$0.isPlaying }
        for controller in ready {
            controller.held = controller
            guard !controller.hasStarted, controller.startsAt > 0 else { continue }
            scene.audio.mixer.seek([controller.sound!.voice], to: controller.startsAt)
        }
        for controller in ready { controller.hasStarted = true }
        scene.audio.play(ready.compactMap(\.sound), in: scene, delay: delay)
    }

    @MainActor
    public func pause() {
        guard let sound, isPlaying else { return }
        entity?.scene?.audio.pause([sound])
        held = nil
    }

    @MainActor
    public func stop() {
        guard let sound, let scene = entity?.scene else { return }
        scene.audio.pause([sound], rewinding: true)
        held = nil
    }

    /// Goes to a time in the sound.
    @MainActor
    public func seek(to time: Duration) {
        guard let sound else { return }
        hasStarted = true
        entity?.scene?.audio.mixer.seek([sound.voice], to: time.inSeconds)
    }

    #if canImport(AVFAudio)
    /// Begins at a host time.
    @MainActor
    public func play(at time: AVAudioTime) throws {
        AudioPlaybackController.play([self], delay: try AudioPlaybackController.delay(until: time))
    }

    static func delay(until time: AVAudioTime) throws -> TimeInterval {
        guard time.isHostTimeValid else { throw RealityKitError.unsupported("Only host times are known here") }
        return AVAudioTime.seconds(forHostTime: time.hostTime) - AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }
    #endif
}

extension Duration {
    var inSeconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}

/// Sounds that play together, as RealityKit's `AudioPlaybackGroupController`.
public class AudioPlaybackGroupController: Identifiable, @unchecked Sendable {

    public typealias ID = UInt64

    @MainActor public let resourcesAndEntities: [(AudioResource, Entity)]
    @MainActor let controllers: [AudioPlaybackController]
    @MainActor private var held: AudioPlaybackGroupController?

    @MainActor
    init(_ resourcesAndEntities: [(AudioResource, Entity)]) throws {
        guard let first = resourcesAndEntities.first else { throw AudioError.empty }
        guard resourcesAndEntities.allSatisfy({ $0.1.scene === first.1.scene }) else { throw AudioError.differentScenes }
        self.resourcesAndEntities = resourcesAndEntities
        controllers = resourcesAndEntities.map { AudioPlaybackController($0.0, on: $0.1) }
        for controller in controllers {
            controller.completionHandler = { [weak self] in
                // Once, though several ended together.
                guard let self, self.held != nil, !self.isPlaying else { return }
                self.held = nil
                self.resourcesAndEntities.first?.1.scene?.post(AudioEvents.PlaybackGroupCompleted(playbackController: self))
            }
        }
    }

    public nonisolated var id: UInt64 { UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue)) }

    @MainActor public var isPlaying: Bool { controllers.contains(where: \.isPlaying) }

    @MainActor
    public func play() { play(delay: 0) }

    @MainActor
    private func play(delay: TimeInterval) {
        AudioPlaybackController.play(controllers, delay: delay)
        if isPlaying { held = self }
    }

    @MainActor
    public func pause() {
        for controller in controllers { controller.pause() }
        held = nil
    }

    @MainActor
    public func stop() {
        for controller in controllers { controller.stop() }
        held = nil
    }

    @MainActor public var speed: Double {
        get { controllers.first?.speed ?? 1 }
        set { for controller in controllers { controller.speed = newValue } }
    }

    @MainActor public var gain: Audio.Decibel {
        get { controllers.first?.gain ?? 0 }
        set { for controller in controllers { controller.gain = newValue } }
    }

    @MainActor
    public func fade(to newValue: Audio.Decibel, duration: TimeInterval) {
        for controller in controllers { controller.fade(to: newValue, duration: duration) }
    }

    @MainActor
    public func seek(to time: Duration) {
        for controller in controllers { controller.seek(to: time) }
    }

    #if canImport(AVFAudio)
    @MainActor
    public func play(at time: AVAudioTime) throws {
        play(delay: try AudioPlaybackController.delay(until: time))
    }
    #endif
}

/// A sound made as it's played, as RealityKit's `AudioGeneratorController`.
public class AudioGeneratorController: @unchecked Sendable {

    @MainActor public private(set) weak var entity: Entity?
    @MainActor public let configuration: AudioGeneratorConfiguration
    @MainActor let sound: SceneSound

    @MainActor
    init(_ configuration: AudioGeneratorConfiguration, on entity: Entity, _ handler: @escaping Audio.GeneratorRenderHandler) throws {
        let channels = Int(configuration.layoutTag & 0xFFFF)
        guard (1...64).contains(channels) else { throw AudioError.tooManyChannels }
        self.entity = entity
        self.configuration = configuration
        sound = SceneSound(entity: entity, voice: AudioVoice(.generator(channels: channels) { first, count, buffers in
            AudioGeneratorController.make(handler, first, count, buffers)
        }), inputMode: .spatial, level: 1, loops: true, mixGroupName: configuration.mixGroupName)
    }

    /// Has the handler fill the channels.
    private static func make(_ handler: Audio.GeneratorRenderHandler, _ first: Double, _ count: Int,
                             _ channels: [UnsafeMutableBufferPointer<Float>]) -> Bool {
        var time = AudioTimeStamp()
        time.mSampleTime = first
        let size = UInt32(count * MemoryLayout<Float>.stride)
        #if canImport(AVFAudio)
        time.mFlags = .sampleTimeValid
        var isSilent = ObjCBool(false)
        let list = AudioBufferList.allocate(maximumBuffers: channels.count)
        defer { list.unsafeMutablePointer.deallocate() }
        for (index, channel) in channels.enumerated() {
            list[index] = AudioBuffer(mNumberChannels: 1, mDataByteSize: size, mData: UnsafeMutableRawPointer(channel.baseAddress))
        }
        let status = handler(&isSilent, &time, AVAudioFrameCount(count), list.unsafeMutablePointer)
        return status == 0 && !isSilent.boolValue
        #else
        var isSilent = false
        var buffers = channels.map { AudioBuffer(mNumberChannels: 1, mDataByteSize: size, mData: UnsafeMutableRawPointer($0.baseAddress)) }
        let status = buffers.withUnsafeMutableBufferPointer { buffers in
            var list = AudioBufferList(mNumberBuffers: UInt32(buffers.count), buffers: buffers.baseAddress!)
            return handler(&isSilent, &time, AVAudioFrameCount(count), &list)
        }
        return status == 0 && !isSilent
        #endif
    }

    @MainActor public var gain: Audio.Decibel {
        get { sound.gain.target }
        set { sound.gain.go(to: newValue, over: 0) }
    }

    @MainActor public var isPlaying: Bool { sound.isPlaying }

    @MainActor
    public func play() {
        guard let scene = entity?.scene, !isPlaying else { return }
        scene.audio.play([sound], in: scene)
    }

    @MainActor
    public func stop() {
        entity?.scene?.audio.pause([sound], rewinding: true)
    }
}

/// What happens to sounds, as RealityKit's `AudioEvents`.
public enum AudioEvents {

    /// A sound came to its end.
    public struct PlaybackCompleted: EntityEvent {
        public var playbackController: AudioPlaybackController

        public var eventEntity: Entity? { MainActor.assumeIsolated { playbackController.entity } }
    }

    /// The last of a group's sounds came to its end.
    public struct PlaybackGroupCompleted: Event {
        public var playbackController: AudioPlaybackGroupController
    }
}

// MARK: - Entities

extension Audio {

    /// Readies sounds to play together, all in one scene.
    @MainActor
    public static func prepareAudio(_ resourcesAndEntities: [(AudioResource, Entity)]) throws -> AudioPlaybackGroupController {
        try AudioPlaybackGroupController(resourcesAndEntities)
    }

    @MainActor @discardableResult
    public static func playAudio(_ resourcesAndEntities: [(AudioResource, Entity)]) throws -> AudioPlaybackGroupController {
        let controller = try prepareAudio(resourcesAndEntities)
        controller.play()
        return controller
    }

    #if canImport(AVFAudio)
    @MainActor @discardableResult
    public static func playAudio(_ resourcesAndEntities: [(AudioResource, Entity)], at time: AVAudioTime) throws -> AudioPlaybackGroupController {
        let controller = try prepareAudio(resourcesAndEntities)
        try controller.play(at: time)
        return controller
    }
    #endif
}

extension Entity {

    /// Readies a sound to play from the entity.
    public func prepareAudio(_ resource: AudioResource) -> AudioPlaybackController {
        AudioPlaybackController(resource, on: self)
    }

    /// Plays a sound from the entity, which needs to be in a scene to be heard.
    @discardableResult
    public func playAudio(_ resource: AudioResource) -> AudioPlaybackController {
        let controller = prepareAudio(resource)
        controller.play()
        return controller
    }

    #if canImport(AVFAudio)
    @discardableResult
    public func playAudio(_ resource: AudioResource, at time: AVAudioTime) throws -> AudioPlaybackController {
        let controller = prepareAudio(resource)
        try controller.play(at: time)
        return controller
    }
    #endif

    /// Readies a sound that a handler makes, on the thread it's played on.
    public func prepareAudio(configuration: AudioGeneratorConfiguration = .init(),
                             _ generatorRenderHandler: @escaping Audio.GeneratorRenderHandler) throws -> AudioGeneratorController {
        try AudioGeneratorController(configuration, on: self, generatorRenderHandler)
    }

    @discardableResult
    public func playAudio(configuration: AudioGeneratorConfiguration = .init(),
                          _ generatorRenderHandler: @escaping Audio.GeneratorRenderHandler) throws -> AudioGeneratorController {
        let controller = try prepareAudio(configuration: configuration, generatorRenderHandler)
        controller.play()
        return controller
    }

    /// Stops the sounds playing from the entity.
    public func stopAllAudio() {
        scene?.audioIfAny?.stop(on: self)
    }

    /// Its component; nil takes it away.
    public var spatialAudio: SpatialAudioComponent? {
        get { components[SpatialAudioComponent.self] }
        set { components[SpatialAudioComponent.self] = newValue }
    }

    public var ambientAudio: AmbientAudioComponent? {
        get { components[AmbientAudioComponent.self] }
        set { components[AmbientAudioComponent.self] = newValue }
    }

    public var channelAudio: ChannelAudioComponent? {
        get { components[ChannelAudioComponent.self] }
        set { components[ChannelAudioComponent.self] = newValue }
    }
}

extension Scene {

    /// Its sounds, made when the first is played.
    var audio: SceneAudio {
        if let audioIfAny { return audioIfAny }
        let made = SceneAudio()
        audioIfAny = made
        return made
    }
}

/// Plays a sound from an entity's `AudioLibraryComponent`, as RealityKit's `PlayAudioAction`.
public struct PlayAudioAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    public var targetEntity: ActionEntityResolution
    public var audioResourceName: String
    public var gain: Audio.Decibel

    /// Whether it pauses, resumes and stops with the animation that plays it.
    public var useControlledPlayback: Bool
    public var animatedValueType: (any AnimatableData.Type)? { nil }

    public init(targetEntity: ActionEntityResolution = .sourceEntity, audioResourceName: String, gain: Audio.Decibel = 0,
                useControlledPlayback: Bool = true) {
        self.targetEntity = targetEntity
        self.audioResourceName = audioResourceName
        self.gain = gain
        self.useControlledPlayback = useControlledPlayback
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let entity = targetEntity.resolve(from: performance.entity),
              let resource = entity.components[AudioLibraryComponent.self]?.resources[audioResourceName] else { return nil }
        let controller = entity.prepareAudio(resource)
        controller.gain = gain
        controller.play()
        guard useControlledPlayback else { return nil }
        return ActionRun(changed: { type in
            if type == .paused { controller.pause() }
            if type == .resumed { controller.play() }
            if type == .terminated { controller.stop() }
        })
    }
}

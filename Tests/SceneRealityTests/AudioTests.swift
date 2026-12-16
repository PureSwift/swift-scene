import Foundation
import SceneCore
@testable import SceneReality
import Testing
#if canImport(AVFAudio)
import AVFAudio
#endif

/// Sounds: read, placed and mixed. Nothing's played out loud: the samples are taken from the scene's mixer.
@MainActor
@Suite struct AudioTests {

    let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
    let root = AnchorEntity(world: SIMD3<Float>(0, 0, 0))

    init() {
        view.scene.addAnchor(root)
        view.scene.audio.output = .none
    }

    func step(_ time: TimeInterval = 0.1) { view.scene.update(deltaTime: time) }

    /// The mixer's next samples, in each ear.
    func heard(_ frames: Int) -> (left: [Float], right: [Float]) {
        let buffer = UnsafeMutableBufferPointer<Float>.allocate(capacity: frames * 2)
        defer { buffer.deallocate() }
        view.scene.audio.mixer.render(buffer)
        return ((0..<frames).map { buffer[$0 * 2] }, (0..<frames).map { buffer[$0 * 2 + 1] })
    }

    func sound(_ channels: [[Float]], rate: Double = 48000, _ configuration: AudioFileResource.Configuration = .init()) -> AudioFileResource {
        AudioFileResource(AudioClip(channels: channels, sampleRate: rate), name: "s", configuration: configuration)
    }

    /// The same sample over and over.
    func steady(_ value: Float = 0.5, _ frames: Int = 48000, _ configuration: AudioFileResource.Configuration = .init()) -> AudioFileResource {
        sound([[Float](repeating: value, count: frames)], configuration)
    }

    func placed(_ position: SIMD3<Float>) -> Entity {
        let entity = Entity()
        entity.position = position
        root.addChild(entity)
        return entity
    }

    func near(_ a: Float, _ b: Float, _ tolerance: Float = 1e-3) -> Bool { abs(a - b) < tolerance }

    // MARK: Descriptions

    @Test func coefficientsFillOctaves() {
        // As Apple's RealityKit fills them.
        let some = Audio.Absorption([1000: 0.5, 4000: 0.8])
        #expect(zip(some.coefficients, [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.65, 0.8, 0.8, 0.8] as [Float]).allSatisfy { near($0, $1) })
        #expect(near(Audio.Absorption([1000: 0.5, 3000: 0.7]).coefficients[6], 0.62618595))
        #expect(Audio.Absorption.uniform(2).coefficients[0] == 2)
        #expect(Audio.Absorption.uniform(0.2).scaled { $0 }.coefficients == [Float](repeating: 1, count: 10))
        #expect(Audio.Material.default.absorption == .uniform(0.2) && Audio.Material.wood.scattering == .uniform(0.5))
        let half = Audio.Material.wood.scalingAbsorption { _ in 0.5 }
        #expect(near(half.absorption.coefficients[0], 0.1205) && half.name == "Wood")
        let literal: Audio.Scattering = [500: 0.1]
        #expect(literal == .uniform(0.1))
    }

    @Test func componentsKeepAndCodeWhatTheyAreGiven() throws {
        let spatial = SpatialAudioComponent(gain: 5, directLevel: -300, reverbLevel: 3, directivity: .beam(focus: 0.5))
        #expect(spatial.distanceAttenuation == .rolloff(factor: 1))
        #expect(try JSONDecoder().decode(SpatialAudioComponent.self, from: JSONEncoder().encode(spatial)) == spatial)
        let entity = Entity()
        entity.spatialAudio = spatial
        #expect(entity.components[SpatialAudioComponent.self] == spatial)
        entity.spatialAudio = nil
        #expect(entity.spatialAudio == nil)
        var group = AudioMixGroup(name: "m")
        group.fade(to: -20, duration: 1)
        #expect(group.gain == -20 && group.speed == 1 && !group.isMuted)
        var groups = AudioMixGroupsComponent(mixGroups: [group, AudioMixGroup(name: "m")])
        #expect(groups.mixGroup(named: "m")?.gain == -20)
        groups.remove(named: "m")
        #expect(groups.mixGroup(named: "m") == nil)
    }

    @Test func roomsEchoByTheirWalls() throws {
        let size = SIMD3<Float>(5, 4, 3)
        func seconds(_ mesh: ReverbMeshResource, _ materials: [Audio.Material]) -> Float {
            Reverb.simulated(mesh: mesh, materials: materials).decay?.seconds ?? 0
        }
        let bare = seconds(.box(size: size), [.marble]), soft = seconds(.box(size: size), [.mattress])
        #expect(bare > 4 && soft < 0.2)
        // Sabine's and Eyring's agree where little's taken in: 0.161 V / (A a).
        #expect(near(bare, 0.161 * 60 / (94 * 0.013), 0.1), "\(bare)")
        let mixed = seconds(.shoebox(size: size), [.marble, .marble, .carpet, .marble, .marble, .marble])
        #expect(mixed < bare && mixed > soft)
        #expect(Reverb.simulated(mesh: .plane(width: 3, depth: 3)).decay == nil && Reverb.anechoic.decay == nil)
        // A model's shape has the same area and volume as the room it is.
        let model = try ReverbMeshResource(from: MeshResource.generateBox(size: size))
        #expect(near(model.volume, 60, 0.01) && near(model.areas.values.reduce(0, +), 94, 0.01))
        #expect(throws: (any Error).self) { try ReverbMeshResource(positions: [.zero], triangleIndices: [0, 0, 1], materials: [0]) }
    }

    // MARK: Files

    static func number(_ value: Int, _ count: Int, big: Bool) -> [UInt8] {
        let bytes = (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        return big ? bytes.reversed() : bytes
    }

    static func wave(_ frames: [[Int]], rate: Int, bits: Int) -> Data {
        let channels = frames[0].count, size = bits / 8
        let samples = frames.flatMap { $0.flatMap { number($0, size, big: false) } }
        var bytes = Array("RIFF".utf8) + number(36 + samples.count, 4, big: false) + Array("WAVEfmt ".utf8) + number(16, 4, big: false)
        bytes += number(1, 2, big: false) + number(channels, 2, big: false) + number(rate, 4, big: false)
        bytes += number(rate * channels * size, 4, big: false) + number(channels * size, 2, big: false) + number(bits, 2, big: false)
        return Data(bytes + Array("data".utf8) + number(samples.count, 4, big: false) + samples)
    }

    static func aiff(_ samples: [Int], rate: Int) -> Data {
        let sound = [UInt8](repeating: 0, count: 8) + samples.flatMap { number($0, 2, big: true) }
        let shift = rate.leadingZeroBitCount
        var common = number(1, 2, big: true) + number(samples.count, 4, big: true) + number(16, 2, big: true)
        common += number(16383 + 63 - shift, 2, big: true) + number(rate << shift, 8, big: true)
        let chunks = Array("COMM".utf8) + number(common.count, 4, big: true) + common + Array("SSND".utf8) + number(sound.count, 4, big: true) + sound
        return Data(Array("FORM".utf8) + number(4 + chunks.count, 4, big: true) + Array("AIFF".utf8) + chunks)
    }

    @Test func readsFiles() async throws {
        let wave = try AudioDecoder.decode(AudioTests.wave([[16384, -32768], [0, 8192]], rate: 22050, bits: 16))
        #expect(wave.channels == [[0.5, 0], [-1, 0.25]] && wave.sampleRate == 22050)
        let deep = try AudioDecoder.decode(AudioTests.wave([[4_194_304], [-8_388_608]], rate: 8000, bits: 24))
        #expect(deep.channels == [[0.5, -1]])
        let eight = try AudioDecoder.decode(AudioTests.wave([[128], [192], [0]], rate: 8000, bits: 8))
        #expect(eight.channels == [[0, 0.5, -1]])
        let aiff = try AudioDecoder.decode(AudioTests.aiff([16384, -16384, 0], rate: 44100))
        #expect(aiff.channels == [[0.5, -0.5, 0]] && aiff.sampleRate == 44100)
        let resource = try await AudioFileResource(from: AudioTests.wave([[0], [0]], rate: 4, bits: 16), configuration: .init(shouldLoop: true))
        #expect(resource.duration == .milliseconds(500) && resource.shouldLoop && resource.inputMode == .spatial)
        await #expect(throws: (any Error).self) { try await AudioFileResource(from: Data([1, 2, 3])) }
        #expect(throws: (any Error).self) { try AudioFileResource.load(named: "nope.wav") }
        #expect(throws: (any Error).self) { try AudioFileGroupResource([]) }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try AudioTests.wave([[0]], rate: 4, bits: 16).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try AudioFileResource.load(contentsOf: url).name == url.lastPathComponent)
        #expect(try AudioFileResource.load(contentsOf: url, withName: "p", inputMode: .ambient).inputMode == .ambient)
    }

    @Test func readsBuffers() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24000))
        buffer.frameLength = 24000
        buffer.floatChannelData![1][7] = 0.25
        let resource = try AudioBufferResource(buffer: buffer)
        #expect(resource.duration == .milliseconds(500) && !resource.shouldLoop && resource.clip.channels[1][7] == 0.25)
    }

    // MARK: Playing

    @Test func controllersPlayInScenes() {
        let apart = Entity().prepareAudio(steady())
        #expect(!apart.isPlaying && apart.gain == 0 && apart.speed == 1 && apart.reverbSendLevel == 0)
        apart.play()
        #expect(!apart.isPlaying)
        apart.speed = 100
        #expect(apart.speed == 4)
        apart.speed = -1
        #expect(apart.speed == 0.25)
        apart.fade(to: -3, duration: 1)
        #expect(apart.gain == -3)

        let entity = placed(SIMD3(0, 0, 1))
        let controller = entity.playAudio(steady())
        #expect(controller.isPlaying)
        controller.pause()
        #expect(!controller.isPlaying && heard(100).left.allSatisfy { $0 == 0 })
        controller.play()
        #expect(controller.isPlaying && heard(100).left.allSatisfy { $0 > 0 })
        entity.stopAllAudio()
        #expect(!controller.isPlaying && heard(100).left.allSatisfy { $0 == 0 })
        controller.play()
        entity.removeFromParent()
        #expect(!controller.isPlaying)
    }

    @Test func endsAndLoops() {
        let entity = placed(SIMD3(0, 0, 1))
        entity.channelAudio = .init()
        var ended = 0, posted = 0
        let hearing = view.scene.subscribe(to: AudioEvents.PlaybackCompleted.self, on: entity) { _ in posted += 1 }
        // Kept by nothing but its sound.
        entity.playAudio(steady(0.5, 1000)).completionHandler = { ended += 1 }
        #expect(heard(1500).left.filter { $0 > 0 }.count == 1000)
        step()
        #expect(ended == 1 && posted == 1)
        step()
        #expect(ended == 1)
        let loop = entity.playAudio(sound([[0.1, 0.2, 0.3]], .init(shouldLoop: true)))
        let side = Float(0.5).squareRoot()
        #expect(zip(heard(7).right, [0.1, 0.2, 0.3, 0.1, 0.2, 0.3, 0.1] as [Float]).allSatisfy { near($0, $1 * side) })
        step()
        #expect(loop.isPlaying)
        loop.stop()
        #expect(ended == 1)
        hearing.cancel()
    }

    @Test func speedAndRateAndTime() {
        let entity = placed(SIMD3(0, 0, 1))
        entity.channelAudio = .init()
        let ramp = (0..<1000).map { Float($0) / 2000 }, side = Float(0.5).squareRoot()
        let slow = entity.playAudio(sound([ramp], rate: 24000))
        #expect(near(heard(101).left[100], 50 / 2000 * side, 1e-4))
        slow.stop()
        let fast = entity.prepareAudio(sound([ramp]))
        fast.speed = 2
        fast.seek(to: .seconds(100.0 / 48000))
        fast.play()
        #expect(near(heard(101).left[100], 300 / 2000 * side, 1e-4))
        fast.seek(to: .zero)
        #expect(near(heard(1).left[0], 0, 1e-4))
    }

    @Test func comesFromWhereItIs() {
        // The camera's 2 m back along z, looking down -z.
        func ears(_ position: SIMD3<Float>, _ component: SpatialAudioComponent = .init(), turned: Quaternion = .identity) -> (Float, Float) {
            let entity = placed(position)
            entity.orientation = turned
            entity.spatialAudio = component
            let controller = entity.playAudio(steady(0.5))
            let both = heard(64)
            controller.stop()
            return (both.left[60] / 0.5, both.right[60] / 0.5)
        }
        let middle = Float(0.5).squareRoot()
        let front = ears(SIMD3(0, 0, 1)), right = ears(SIMD3(1, 0, 2)), left = ears(SIMD3(-1, 0, 2))
        #expect(near(front.0, middle) && near(front.1, middle))
        #expect(near(right.0, 0) && near(right.1, 1) && near(left.0, 1) && near(left.1, 0))
        // Half at twice the distance, and not louder within a metre.
        #expect(near(ears(SIMD3(0, 0, -2)).0, middle / 4) && near(ears(SIMD3(0, 0, 1.5)).0, middle))
        #expect(near(ears(SIMD3(0, 0, -2), .init(distanceAttenuation: .rolloff(factor: 0))).0, middle))
        #expect(near(ears(SIMD3(0, 0, 1), .init(gain: -20)).0, middle / 10) && near(ears(SIMD3(0, 0, 1), .init(directLevel: -.infinity)).0, 0))
        // Its front is -z, away from the camera here; turned about, it faces it.
        let beam = SpatialAudioComponent(directivity: .beam(focus: 1))
        #expect(near(ears(SIMD3(0, 0, 1), beam).0, 0))
        #expect(near(ears(SIMD3(0, 0, 1), beam, turned: Quaternion(angle: .pi, around: SIMD3(0, 1, 0))).0, middle))
        // Heard from an entity.
        let listener = placed(SIMD3(5, 0, 2))
        view.audioListener = listener
        #expect(near(ears(SIMD3(4, 0, 2)).0, 1))
    }

    @Test func surroundsAndPassesStraightThrough() {
        let entity = placed(SIMD3(9, 0, 0))
        let stereo = sound([[Float](repeating: 0.4, count: 9000), [Float](repeating: 0, count: 9000)])
        entity.channelAudio = .init()
        let straight = entity.playAudio(stereo)
        let both = heard(10)
        #expect(near(both.left[5], 0.4) && both.right[5] == 0)
        straight.stop()
        entity.channelAudio = nil
        entity.ambientAudio = .init()
        let around = entity.playAudio(stereo)
        let ahead = heard(10)
        #expect(ahead.left[5] > ahead.right[5] && ahead.right[5] > 0.05)
        // Turned half about, its left's behind on the right.
        entity.orientation = Quaternion(angle: .pi, around: SIMD3(0, 1, 0))
        step()
        _ = heard(512)
        let behind = heard(10)
        #expect(near(behind.right[5], ahead.left[5]) && near(behind.left[5], ahead.right[5]))
        around.stop()
    }

    @Test func groupsFadeTogether() {
        let parent = placed(.zero), entity = Entity()
        parent.addChild(entity)
        entity.channelAudio = .init()
        var group = AudioMixGroup(name: "m")
        parent.components.set(AudioMixGroupsComponent(mixGroups: [group]))
        entity.playAudio(steady(0.5, 480_000, .init(mixGroupName: "m")))
        func level() -> Float {
            _ = heard(512)
            return heard(1).left[0] / 0.5 / Float(0.5).squareRoot()
        }
        #expect(near(level(), 1))
        group.fade(to: -.infinity, duration: 1)
        parent.components.set(AudioMixGroupsComponent(mixGroups: [group]))
        step(0)
        #expect(near(level(), 1))
        step(0.25)
        #expect(near(level(), 0.75))
        step(0.75)
        #expect(near(level(), 0))
        group.gain = 0
        parent.components.set(AudioMixGroupsComponent(mixGroups: [group]))
        step(0)
        #expect(near(level(), 1))
        group.isMuted = true
        parent.components.set(AudioMixGroupsComponent(mixGroups: [group]))
        step(0)
        #expect(near(level(), 0))
    }

    @Test func roomsEcho() {
        let entity = placed(SIMD3(0, 0, 1))
        let click = sound([[1] + [Float](repeating: 0, count: 10)])
        entity.playAudio(click)
        #expect(heard(9600).left[100...].allSatisfy { $0 == 0 })
        step()
        let room = placed(.zero)
        room.components.set(ReverbComponent(reverb: .preset(.concertHall)))
        func tail() -> (early: Float, late: Float) {
            entity.playAudio(click)
            let left = heard(48000 * 3).left
            func energy(_ range: Range<Int>) -> Float { left[range].reduce(0) { $0 + $1 * $1 } }
            step()
            return (energy(2000..<26000), energy(96000..<120_000))
        }
        let hall = tail()
        #expect(hall.early > 0 && hall.late > 0 && hall.late < hall.early / 100, "\(hall)")
        room.components.set(ReverbComponent(reverb: .preset(.verySmallRoomBright)))
        step()
        #expect(tail().late < hall.late / 1000)
        entity.spatialAudio = .init(reverbLevel: -.infinity)
        #expect(tail().early < 1e-9)
    }

    @Test func groupsPlayTogether() throws {
        let a = placed(SIMD3(0, 0, 1)), b = placed(SIMD3(0, 0, 1))
        var ended = 0
        let hearing = view.scene.subscribe(to: AudioEvents.PlaybackGroupCompleted.self) { _ in ended += 1 }
        let group = try Audio.playAudio([(steady(0.1, 100), a), (steady(0.1, 300), b)])
        #expect(group.isPlaying && group.resourcesAndEntities.count == 2)
        let left = heard(500).left
        #expect(near(left[50], 0.2 * Float(0.5).squareRoot()) && near(left[200], 0.1 * Float(0.5).squareRoot()))
        step()
        #expect(!group.isPlaying && ended == 1)
        #expect(throws: (any Error).self) { try Audio.prepareAudio([]) }
        #expect(throws: (any Error).self) { try Audio.prepareAudio([(steady(), a), (steady(), Entity())]) }
        hearing.cancel()
    }

    @Test func choosesAnotherOfAGroup() throws {
        let resources = (0..<3).map { _ in steady() }
        let group = try AudioFileGroupResource(resources)
        var last: AudioClip?
        for _ in 0..<20 {
            let clip = try #require(group.choose()).clip
            #expect(clip !== last)
            last = clip
        }
    }

    @Test func generatorsMakeTheirOwn() throws {
        let entity = placed(SIMD3(0, 0, 1))
        entity.channelAudio = .init()
        let controller = try entity.playAudio(configuration: .init(layoutTag: kAudioChannelLayoutTag_Stereo)) { _, time, count, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            for (channel, buffer) in buffers.enumerated() {
                let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
                for frame in 0..<Int(count) { samples[frame] = (Float(time.pointee.mSampleTime) + Float(frame)) / 10000 * Float(channel + 1) }
            }
            return 0
        }
        #expect(controller.isPlaying)
        let both = heard(1000)
        #expect(near(both.left[900], 0.09, 1e-4) && near(both.right[900], 0.18, 1e-4))
        controller.stop()
        #expect(!controller.isPlaying && heard(10).left[5] == 0)
    }

    @Test func actionsPlaySounds() throws {
        let entity = placed(SIMD3(0, 0, 1))
        entity.components.set(["bell": steady()] as AudioLibraryComponent)
        let controller = entity.playAnimation(try .makeActionAnimation(for: PlayAudioAction(audioResourceName: "bell", gain: -6), duration: 10))
        step()
        let sound = try #require(view.scene.audio.sounds.first)
        #expect(sound.gain.target == -6 && sound.isPlaying)
        controller.stop()
        step()
        #expect(view.scene.audio.sounds.isEmpty)
    }

    @Test func calibratesAndNormalizes() throws {
        func level(_ configuration: AudioFileResource.Configuration) throws -> Float { try #require(steady(0.01, 100, configuration).choose()).level }
        #expect(near(try level(.init(normalization: .dynamic)), 10))
        #expect(near(try level(.init(calibration: .relative(dBSPL: 20))), 10))
        #expect(near(try level(.init(calibration: .absolute(dBSPL: 80))), 10))
    }
}

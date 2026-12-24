import Foundation
import Testing
@testable import SceneReality
import SceneCore

@Suite("Animation")
@MainActor
struct AnimationTests {

    /// A view with an anchor in its scene, and the entity on it.
    private func stage() -> (ARView, Entity) {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), backend: HeadlessRenderBackend())
        let anchor = AnchorEntity(world: SIMD3<Float>.zero)
        let entity = ModelEntity(mesh: .generateBox(size: 1), materials: [SimpleMaterial()])
        anchor.addChild(entity)
        view.scene.addAnchor(anchor)
        view.update(atTime: 0)
        return (view, entity)
    }

    /// An update without time: the first shows an animation at its start, and one after its end ends it.
    private func begin(_ view: ARView) { view.scene.update(deltaTime: 0) }

    @Test("Outside a scene, an animation's controller isn't valid and nothing moves")
    func outsideScene() {
        let entity = Entity()
        let controller = entity.move(to: Transform(translation: [1, 2, 3]), relativeTo: nil, duration: 0)
        #expect(!controller.isValid)
        #expect(!controller.isPlaying)
        #expect(controller.duration == 0)
        #expect(entity.position == .zero)
    }

    @Test("Moving over a time follows the timing function, then holds at the target")
    func move() {
        let (view, entity) = stage()
        var events: [String] = []
        let subscriptions = [
            view.scene.subscribe(to: AnimationEvents.PlaybackStarted.self) { _ in events.append("started") },
            view.scene.subscribe(to: AnimationEvents.PlaybackCompleted.self) { _ in events.append("completed") },
            view.scene.subscribe(to: AnimationEvents.PlaybackTerminated.self) { _ in events.append("terminated") },
        ]
        let controller = entity.move(to: Transform(translation: [2, 0, 0]), relativeTo: nil, duration: 2,
                                     timingFunction: .linear)
        #expect(controller.isPlaying)
        #expect(controller.duration == 2)
        begin(view)
        view.update(atTime: 0.5)
        #expect(close(entity.position, SIMD3(0.5, 0, 0)))
        view.update(atTime: 1)
        #expect(close(entity.position, SIMD3(1, 0, 0)))
        view.update(atTime: 3)
        #expect(close(entity.position, SIMD3(2, 0, 0)))
        // Its end shows, and the next update ends it.
        #expect(controller.isPlaying && controller.time == 3)
        begin(view)
        #expect(controller.isComplete)
        #expect(!controller.isValid)
        #expect(events == ["started", "completed", "terminated"])
        view.update(atTime: 4)
        #expect(close(entity.position, SIMD3(2, 0, 0)))
        _ = subscriptions
    }

    @Test("Moving relative to another entity lands in that entity's space")
    func moveRelative() {
        let (view, entity) = stage()
        let reference = Entity()
        reference.position = SIMD3(0, 5, 0)
        entity.move(to: Transform(translation: [1, 0, 0]), relativeTo: reference, duration: 0)
        #expect(entity.position == .zero, "it moves when the scene updates")
        begin(view)
        #expect(close(entity.position(relativeTo: nil), SIMD3(1, 5, 0)))
        view.update(atTime: 1)
        #expect(close(entity.position(relativeTo: nil), SIMD3(1, 5, 0)))
    }

    @Test("Timing functions ease as Core Animation's do")
    func timing() {
        #expect(close(AnimationTimingFunction.linear.progress(0.3), 0.3))
        #expect(close(AnimationTimingFunction.easeInOut.progress(0.5), 0.5, 1e-3))
        #expect(close(AnimationTimingFunction.default.progress(0.5), 0.8024, 1e-3))
        #expect(AnimationTimingFunction.easeIn.progress(0.25) < 0.25)
        #expect(AnimationTimingFunction.easeOut.progress(0.25) > 0.25)
        #expect(AnimationTimingFunction.easeIn.progress(1) == 1)
    }

    @Test("Durations add up as RealityKit's do")
    func durations() throws {
        let a = FromToByAnimation<Float>(from: 0, to: 1, duration: 2, bindTarget: .opacity)
        #expect(a.repeated(count: 3).duration == 2)
        #expect(a.repeated(count: 3).trimDuration == 6)
        #expect(a.repeated(count: 3).repeatMode == .repeat)
        #expect(a.repeatingForever().trimDuration == .infinity)
        let first = try AnimationResource.generate(with: a)
        let second = try AnimationResource.generate(with: FromToByAnimation<Float>(from: 0, to: 1, duration: 3,
                                                                                    bindTarget: .opacity))
        let sequence = try AnimationResource.sequence(with: [first, second])
        #expect(sequence.definition.duration == 5)
        let view = try #require((sequence.definition as? AnimationGroup)?.group.last as? AnimationView)
        #expect(view.delay == 2)
        #expect(view.duration == 5)
        #expect(try AnimationResource.group(with: [first, second]).definition.duration == 3)
        #expect(first.repeat(count: 2).definition.duration == 4)
        #expect(first.repeat().definition.duration == .infinity)
        #expect(first.repeat(duration: 5).definition.duration == 5)
        #expect(SampledAnimation<Float>(frames: [0, 1, 2, 3], frameInterval: 0.5).duration == 2)
    }

    @Test("A sampled animation's start and end can be set, and are played as RealityKit plays them")
    func sampledTimes() throws {
        func sampled(_ change: (inout SampledAnimation<Float>) -> Void) -> SampledAnimation<Float> {
            var animation = SampledAnimation<Float>(frames: [0, 0.1, 0.2, 0.3, 0.4], frameInterval: 0.5, bindTarget: .opacity)
            change(&animation)
            return animation
        }
        func times(_ change: (inout SampledAnimation<Float>) -> Void) -> [TimeInterval] {
            let animation = sampled(change)
            return [animation.start, animation.end, animation.duration]
        }
        #expect(times { _ in } == [0, 2.5, 2.5])
        #expect(times { $0.start = 1 } == [1, 2.5, 2.5])
        #expect(times { $0.end = 1 } == [0, 1, 1])
        #expect(times { $0.duration = 5 } == [0, 5, 5])
        #expect(times { $0.frameInterval = 1 } == [0, 5, 5])
        #expect(times { $0.end = 1; $0.frames = [1] } == [0, 1, 1])

        func played(_ change: (inout SampledAnimation<Float>) -> Void, at time: TimeInterval) throws -> Float {
            let (view, entity) = stage()
            var animation = sampled(change)
            animation.fillMode = .both
            entity.playAnimation(try .generate(with: animation))
            begin(view)
            view.update(atTime: time)
            return entity.components[OpacityComponent.self]?.opacity ?? -1
        }
        // The first frame's held until the start, and the last is shown from the end, whatever's left out.
        #expect(close(try played({ $0.start = 1 }, at: 0.75), 0))
        #expect(close(try played({ $0.start = 1 }, at: 1.25), 0.05))
        #expect(close(try played({ $0.start = 1 }, at: 2.25), 0.25))
        #expect(close(try played({ $0.start = 1 }, at: 2.5), 0.4))
        #expect(close(try played({ $0.end = 1 }, at: 0.75), 0.15))
        #expect(close(try played({ $0.end = 1 }, at: 1), 0.4))
        #expect(close(try played({ $0.end = 3 }, at: 2.75), 0.4))
    }

    @Test("Repeats loop and autoreverse, and cumulative ones loop too, as RealityKit's do")
    func repeats() throws {
        let (view, entity) = stage()
        var loops = 0
        let subscription = view.scene.subscribe(to: AnimationEvents.PlaybackLooped.self, on: entity) { _ in loops += 1 }
        let fade = FromToByAnimation<Float>(from: 0, to: 1, duration: 1, bindTarget: .opacity)
        let controller = entity.playAnimation(try .generate(with: fade.repeated(count: 3)))
        #expect(controller.duration == 3)
        begin(view)
        view.update(atTime: 1.25)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0.25))
        view.update(atTime: 2.5)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0.5))
        #expect(loops == 2)
        view.update(atTime: 3.5)
        begin(view)
        #expect(controller.isComplete)
        // RealityKit ends a repeat where its next pass would start.
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0))
        #expect(loops == 2)

        var bounce = fade
        bounce.repeatMode = .autoReverse
        entity.playAnimation(try .generate(with: bounce.trimmed(duration: 2)))
        begin(view)
        view.update(atTime: 4.75)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0.75))

        let step = FromToByAnimation<Transform>(from: Transform(), to: Transform(translation: [1, 0, 0]), duration: 1,
                                                repeatMode: .cumulative)
        entity.playAnimation(try .generate(with: step.trimmed(duration: 3)))
        begin(view)
        view.update(atTime: 7)
        #expect(close(entity.position, SIMD3(0.25, 0, 0)))
        _ = subscription
    }

    @Test("Repeats end, and play backwards, as RealityKit's were measured to", arguments: [
        ("repeat", AnimationRepeatMode.repeat, 0.5, 1, 1, [0, 2.5, 5, 7.5, 0, 2.5, 5, 7.5, 0, 0]),
        ("part of a repeat", .repeat, 0.4375, 1, 1, [0, 2.5, 5, 7.5, 0, 2.5, 5, 7.5, 7.5]),
        ("autoreverse", .autoReverse, 0.5, 1, 1, [0, 2.5, 5, 7.5, 10, 7.5, 5, 2.5, 0, 0]),
        ("cumulative", .cumulative, 0.5, 1, 1, [0, 2.5, 5, 7.5, 0, 2.5, 5, 7.5, 0, 0]),
        ("its own speed", .none, 0.25, -1, 1, [10, 7.5, 5, 2.5, 0, 0]),
        ("part, backwards", .none, 0.1875, -1, 1, [7.5, 5, 2.5, 0, 0]),
        ("its controller's", .none, 0.25, 1, -1, [10, 7.5, 5, 2.5, 0, 0]),
        ("both", .none, 0.25, -1, -1, [0, 2.5, 5, 7.5, 10, 10]),
        ("repeat, backwards", .repeat, 0.5, 1, -1, [10, 7.5, 5, 2.5, 10, 7.5, 5, 2.5, 10, 10]),
        ("autoreverse, backwards", .autoReverse, 0.5, -1, 1, [10, 7.5, 5, 2.5, 0, 2.5, 5, 7.5, 10, 10]),
    ] as [(String, AnimationRepeatMode, TimeInterval, Float, Float, [Float])])
    func ends(_ name: String, _ mode: AnimationRepeatMode, trim: TimeInterval, speed: Float, pace: Float, places: [Float]) throws {
        let (view, entity) = stage()
        var clip = FromToByAnimation<Transform>(from: Transform(), to: Transform(translation: [10, 0, 0]), duration: 0.25,
                                                timing: .linear, bindTarget: .transform, repeatMode: mode, trimDuration: trim)
        clip.speed = speed
        let controller = entity.playAnimation(try .generate(with: clip))
        controller.speed = pace
        for (index, place) in places.enumerated() {
            #expect(controller.isValid)
            view.scene.update(deltaTime: 0.0625)
            #expect(close(entity.position.x, place), "\(name) \(index)")
        }
        #expect(!controller.isValid)
    }

    @Test("Playing replaces what was playing, unless it composes; stopping terminates")
    func handoff() throws {
        let (view, entity) = stage()
        var terminated = 0
        let subscription = view.scene.subscribe(to: AnimationEvents.PlaybackTerminated.self) { _ in terminated += 1 }
        let first = entity.move(to: Transform(translation: [1, 0, 0]), relativeTo: nil, duration: 1)
        begin(view)
        let second = entity.playAnimation(try .generate(with: FromToByAnimation<Float>(to: 0.5, bindTarget: .opacity)))
        #expect(first.isStopped && first.isValid && !first.isPlaying && terminated == 0)
        begin(view)
        #expect(!first.isValid && terminated == 1)
        let third = entity.playAnimation(try .generate(with: FromToByAnimation<Float>(to: 0, bindTarget: .opacity)),
                                         handoffType: .compose)
        #expect(second.isPlaying)
        begin(view)
        third.stop()
        begin(view)
        #expect(terminated == 2)
        entity.stopAllAnimations()
        begin(view)
        #expect(!second.isValid)
        #expect(terminated == 3)
        // Stopped before it's shown, it never was.
        let never = entity.move(to: Transform(translation: [7, 0, 0]), relativeTo: nil, duration: 0)
        never.stop()
        begin(view)
        #expect(!never.isValid && terminated == 3 && entity.position.x != 7)
        _ = subscription
    }

    @Test("A paused animation waits, and its time can be set")
    func pause() throws {
        let (view, entity) = stage()
        let animation = FromToByAnimation<Float>(from: 0, to: 1, duration: 2, bindTarget: .opacity)
        let controller = entity.playAnimation(try .generate(with: animation), startsPaused: true)
        #expect(controller.isPaused)
        #expect(controller.isValid)
        view.update(atTime: 1)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0))
        controller.time = 1.5
        #expect(controller.time == 1.5)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0))
        begin(view)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0.75))
        controller.resume()
        controller.speed = 2
        // It goes on from the update after the next.
        view.update(atTime: 1.1)
        #expect(controller.time == 1.5)
        view.update(atTime: 1.2)
        #expect(abs(controller.time - 1.7) < 1e-9)
        controller.pause()
        view.update(atTime: 1.25)
        view.update(atTime: 1.5)
        #expect(abs(controller.time - 1.8) < 1e-9)
    }

    @Test("Sampled, orbit and named entity targets animate")
    func definitions() throws {
        let (view, entity) = stage()
        let child = Entity()
        child.name = "child"
        entity.addChild(child)
        let samples = SampledAnimation<Float>(frames: [0, 1, 0.5], frameInterval: 1, bindTarget: .opacity)
        entity.playAnimation(try .generate(with: samples))
        begin(view)
        view.update(atTime: 1.5)
        #expect(close(entity.components[OpacityComponent.self]?.opacity ?? -1, 0.75))

        let orbit = OrbitAnimation(duration: 4, axis: [0, 1, 0], startTransform: Transform(translation: [1, 0, 0]),
                                   spinClockwise: false, bindTarget: BindTarget.entity("child").transform)
        entity.playAnimation(try .generate(with: orbit))
        begin(view)
        view.update(atTime: 2.5)
        // A quarter of the way round, counterclockwise about +y, +x goes to -z.
        #expect(close(child.position, SIMD3(0, 0, -1)))
    }

    @Test("A USD stage's time samples play as the file's animation")
    func usdAnimation() async throws {
        let url = try #require(Bundle.module.url(forResource: "animated", withExtension: "usda", subdirectory: "Fixtures"))
        let file = try await Entity(contentsOf: url)
        #expect(file.availableAnimations.map(\.name) == ["default subtree animation"])
        #expect(file.availableAnimations.first?.definition.duration == 1)
        let (view, _) = stage()
        view.scene.anchors[0].addChild(file)
        let mover = try #require(file.findEntity(named: "Mover"))
        let controller = file.playAnimation(named: "default subtree animation")
        #expect(controller.isPlaying)
        begin(view)
        view.update(atTime: 0.5)
        #expect(close(mover.position, SIMD3(1, 0, 0)))
        view.update(atTime: 2)
        #expect(close(mover.position, SIMD3(2, 0, 0)))
        begin(view)
        #expect(controller.isComplete)

        // A clone plays it on its own entities.
        let copy = file.clone(recursive: true)
        view.scene.anchors[0].addChild(copy)
        copy.playAnimation(copy.availableAnimations[0])
        begin(view)
        view.update(atTime: 2.25)
        #expect(close(try #require(copy.findEntity(named: "Mover")).position, SIMD3(0.5, 0, 0)))
        #expect(close(mover.position, SIMD3(2, 0, 0)))
    }

    @Test("A glTF animation plays by its name, moving nodes and morphing meshes")
    func gltfAnimation() async throws {
        let url = try #require(Bundle.module.url(forResource: "animated", withExtension: "gltf", subdirectory: "Fixtures"))
        let file = try await Entity(contentsOf: url)
        #expect(file.availableAnimations.map(\.name) == ["Slide"])
        #expect(file.availableAnimations.first?.definition.duration == 1)
        let (view, _) = stage()
        view.scene.anchors[0].addChild(file)
        let mover = try #require(file.findEntity(named: "Mover"))
        // A morphed mesh is its node's own model.
        let triangle = try #require(mover as? ModelEntity)
        let mesh = try #require(triangle.model?.mesh)
        file.playAnimation(named: "Slide")
        begin(view)
        view.update(atTime: 0.5)
        #expect(close(mover.position, SIMD3(1, 0, 0)))
        #expect(triangle.blendWeights == [[0.5]])
        #expect(close(triangle.drawnMesh(mesh).mesh.positions[1], SIMD3(1, 0, 0.5)))
        view.update(atTime: 0.75)
        #expect(close(triangle.drawnMesh(mesh).mesh.positions[1], SIMD3(1, 0, 0.75)))
        // Its mesh resource, which others may share, stays as it was.
        #expect(triangle.model?.mesh === mesh && close(mesh.mesh.positions[1], SIMD3(1, 0, 0)))
    }

    // MARK: Blending

    /// An animation holding the opacity at a value for ten seconds.
    private func hold(_ value: Float, layer: Int32 = 0) throws -> AnimationResource {
        try .generate(with: FromToByAnimation<Float>(from: value, to: value, duration: 10, bindTarget: .opacity,
                                                     blendLayer: layer))
    }

    private func opacity(_ entity: Entity) -> Float { entity.components[OpacityComponent.self]?.opacity ?? -1 }

    @Test("An animation played with a transition eases in over it, from where the one it replaces stops")
    func transition() throws {
        let (view, entity) = stage()
        var terminated = 0
        let subscription = view.scene.subscribe(to: AnimationEvents.PlaybackTerminated.self) { _ in terminated += 1 }
        let first = entity.playAnimation(try hold(0.2))
        view.update(atTime: 0.1)
        #expect(close(opacity(entity), 0.2))
        let second = entity.playAnimation(try hold(1), transitionDuration: 1)
        begin(view)
        #expect(close(opacity(entity), 0.2))
        #expect(!first.isValid && terminated == 1)
        view.update(atTime: 0.3)
        #expect(close(opacity(entity), 0.2 + 0.8 * 0.104))
        view.update(atTime: 0.6)
        #expect(close(opacity(entity), 0.6))
        view.update(atTime: 1.1)
        #expect(close(opacity(entity), 1))
        #expect(first.isStopped && terminated == 1)
        #expect(second.isPlaying)
        _ = subscription
    }

    @Test("Animations mix by their blend factors, lower layers first, then in the order they started")
    func layers() throws {
        let (view, entity) = stage()
        entity.playAnimation(try hold(0.2))
        let over = entity.playAnimation(try hold(1), handoffType: .compose)
        over.blendFactor = 0.25
        view.update(atTime: 0.1)
        #expect(close(opacity(entity), 0.4))

        // Beneath, on a lower layer, it's covered by the full-weight animation above it.
        let beneath = entity.playAnimation(try hold(0.9), blendLayerOffset: -1, handoffType: .compose)
        view.update(atTime: 0.2)
        #expect(close(opacity(entity), 0.4))
        // On a higher layer, it covers them.
        beneath.stop()
        let above = entity.playAnimation(try hold(0.9, layer: 1), handoffType: .compose)
        view.update(atTime: 0.3)
        #expect(close(opacity(entity), 0.9))
        #expect(above.layer == 1)
    }

    @Test("What's beneath an animation is the value from before it, however many updates it plays for")
    func bases() throws {
        let (view, entity) = stage()
        entity.components.set(OpacityComponent(opacity: 0.8))
        let half = entity.playAnimation(try hold(0.2))
        half.blendFactor = 0.5
        for _ in 0..<5 {
            begin(view)
            #expect(close(opacity(entity), 0.5))
        }
        // What's set as it plays is written over, and not kept.
        entity.components.set(OpacityComponent(opacity: 0.1))
        begin(view)
        #expect(close(opacity(entity), 0.5))
        half.blendFactor = 0
        begin(view)
        #expect(close(opacity(entity), 0.8))
        half.blendFactor = 1
        begin(view)
        // One stopping beneath another that's playing takes its value with it.
        let above = entity.playAnimation(try hold(1), handoffType: .compose)
        above.blendFactor = 0.5
        begin(view)
        #expect(close(opacity(entity), 0.6))
        half.stop()
        begin(view)
        #expect(close(opacity(entity), 0.6))
        begin(view)
        #expect(close(opacity(entity), 0.9))
        // The last to stop leaves what's there, and the next goes over it.
        above.stop()
        begin(view)
        #expect(close(opacity(entity), 0.9))
        let next = entity.playAnimation(try hold(0.1))
        next.blendFactor = 0.5
        begin(view)
        #expect(close(opacity(entity), 0.5))
    }

    @Test("A transition goes at its animation's speed, waits as it's paused, and starts from where another had got to")
    func transitions() throws {
        func run(_ times: Int, _ each: (Int, AnimationPlaybackController) -> Void = { _, _ in }) throws -> [Float] {
            let (view, entity) = stage()
            entity.components.set(OpacityComponent(opacity: 0))
            let controller = entity.playAnimation(try hold(1), transitionDuration: 1)
            return (0..<times).map { index in
                each(index, controller)
                view.scene.update(deltaTime: 0.25)
                return (opacity(entity) * 1e4).rounded() / 1e4
            }
        }
        #expect(zip(try run(6), [0, 0.15625, 0.5, 0.84375, 1, 1]).allSatisfy { close($0, $1) })
        #expect(try run(4) { index, controller in if index == 0 { controller.speed = 2 } } == [0, 0.5, 1, 1])
        let paused = try run(6) { index, controller in
            if index == 2 { controller.pause() }
            if index == 4 { controller.resume() }
        }
        #expect(paused[2] == 0.5 && paused[3] == 0.5 && paused[4] == 0.5 && close(paused[5], 0.8438, 1e-3))

        let (view, entity) = stage()
        entity.playAnimation(try hold(0))
        begin(view)
        entity.playAnimation(try hold(1), transitionDuration: 1)
        for _ in 0..<3 { view.scene.update(deltaTime: 0.25) }
        #expect(close(opacity(entity), 0.5))
        // That one stops three quarters through, at 0.84375.
        entity.playAnimation(try hold(0), transitionDuration: 1)
        view.scene.update(deltaTime: 0.25)
        #expect(close(opacity(entity), 0.84375))
        view.scene.update(deltaTime: 0.5)
        #expect(close(opacity(entity), 0.421875))
    }

    /// How much of an animation shows over another at each tenth of a second, measured in RealityKit's `RealityRenderer`
    /// on macOS 27.
    @Test("Played backwards, or turned round, it blends in and out as RealityKit's does")
    func backwardsBlends() throws {
        func expect(_ name: String, over transition: TimeInterval = 1, _ expected: [Float], _ change: (Int, AnimationPlaybackController) -> Void) throws {
            let (view, entity) = stage()
            entity.playAnimation(try hold(0))
            view.scene.update(deltaTime: 0.1)
            let controller = entity.playAnimation(try hold(1), transitionDuration: transition, handoffType: .compose)
            let shown = expected.indices.map { index in
                change(index, controller)
                view.scene.update(deltaTime: 0.1)
                return opacity(entity)
            }
            #expect(zip(shown, expected).allSatisfy { close($0, $1, 2e-3) }, "\(name): \(shown), not \(expected)")
        }
        try expect("turned", [0, 0.028, 0.104, 0.216, 0.352, 0.784, 0.896, 0.972, 1, 0.972, 0.896, 0.784, 0.648, 0.5]) { if $0 == 4 { $1.speed = -1 } }
        try expect("turned twice", [0, 0.028, 0.104, 0.216, 0.352, 0.5, 0.648, 0.784, 0.896, 0.216, 0.352, 0.5, 0.648, 0.5, 0.648, 0.784, 0.896, 0.972]) {
            if $0 == 8 { $1.speed = -1 }
            if $0 == 12 { $1.speed = 1 }
        }
        try expect("from the start", [0, 0.972, 0.896, 0.784, 0.648, 0.5, 0.352, 0.216, 0.104, 0.028]) { if $0 == 0 { $1.speed = -1 } }
        try expect("from past it", [0, 1, 1, 1, 1, 1, 1]) { if $0 == 0 { ($1.speed, $1.time) = (-1, 1.2) } }
        try expect("sought past it and back", [0, 0.028, 0.104, 0.216, 1, 1, 1, 1]) {
            if $0 == 3 { $1.time = 1.5 }
            if $0 == 6 { $1.time = 0.2 }
        }
        try expect("out", over: 0, [1, 1, 1, 1, 0.104, 0.352, 0.648, 0.896, 1]) {
            if $0 == 0 { ($1.speed, $1.time) = (-1, 2) }
            if $0 == 3 { $1.stop(blendOutDuration: 0.5) }
        }
        try expect("out, turned", over: 0, [1, 1, 1, 1, 0.957, 0.844, 0.684, 0.156, 0.043, 0, 0.043, 0.156, 0.316, 0.5]) {
            if $0 == 3 { $1.stop(blendOutDuration: 0.8) }
            if $0 == 6 { $1.speed = -1 }
        }
    }

    @Test("Stopping with a blend-out fades the animation away over the time, then terminates it")
    func blendOut() throws {
        let (view, entity) = stage()
        entity.playAnimation(try hold(0.2))
        let over = entity.playAnimation(try hold(1), handoffType: .compose)
        view.update(atTime: 0.1)
        #expect(close(opacity(entity), 1))
        over.stop(blendOutDuration: 1)
        #expect(over.isPlaying)
        begin(view)
        over.pause()
        view.update(atTime: 0.35)
        #expect(close(opacity(entity), 1 - 0.8 * 0.15625))
        view.update(atTime: 0.6)
        #expect(close(opacity(entity), 0.6))
        view.update(atTime: 1.2)
        begin(view)
        #expect(over.isStopped && !over.isValid)
        #expect(close(opacity(entity), 0.2))
    }

    @Test("Replacing on one layer leaves other layers playing; replacing all, or the default, stops them all")
    func replaceLayers() throws {
        let (view, entity) = stage()
        let base = entity.playAnimation(try hold(0.2))
        let upper = entity.playAnimation(try hold(0.5), blendLayerOffset: 1, handoffType: .compose)
        let next = entity.playAnimation(try hold(0.7), blendLayerOffset: 1,
                                        handoffType: .replace(applyToAllLayers: false))
        #expect(base.isPlaying && upper.isStopped && next.isPlaying)
        entity.playAnimation(try hold(0.9), handoffType: .replace(applyToAllLayers: true))
        #expect(base.isStopped && next.isStopped)
        _ = view
    }
}

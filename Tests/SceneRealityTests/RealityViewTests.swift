#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import Metal
import SceneCore
@_spi(SceneRealityEngine) @testable import SceneReality
@testable import SceneRealityPhysics
@testable import SceneRealityUI
import SceneSDL
import SDL3Swift
import Spatial
import SwiftUI
import Testing

/// Whether there's a display to show windows on.
@MainActor private func hasVideo() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// A `RealityView` in a window, as an app has it.
@MainActor
@Suite(.serialized, .enabled { try await hasVideo() }) struct RealityViewTests {

    /// What the views below tell of.
    @MainActor @Observable final class Record {
        var offset: Float = 0
        @ObservationIgnored var content: RealityViewCameraContent?
        @ObservationIgnored var updates: [Float] = []
        @ObservationIgnored var tapped: [Entity] = []
        @ObservationIgnored var places: [SIMD3<Float>] = []
        @ObservationIgnored var own = 0
        let box = ModelEntity(mesh: .generateBox(size: 1), materials: [UnlitMaterial(color: .red)])
    }

    struct Shown: View {
        let record: Record

        var body: some View {
            RealityView { content in
                record.box.generateCollisionShapes(recursive: false)
                record.box.components.set(InputTargetComponent())
                content.add(record.box)
                record.content = content
            } update: { content in
                record.updates.append(record.offset)
                content.entities.first?.position.x = record.offset
            }
            .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                record.tapped.append(value.entity)
                if let place = value.unproject(\.location, to: .scene) { record.places.append(place) }
            })
            .padding(.top, 100)
        }
    }

    private func show(_ view: some View) -> NSWindow {
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 200, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        return window
    }

    /// Waits until it's done, for 30 seconds or so of turns on the main thread. They're counted rather than timed: other
    /// tests drawing there can keep it for minutes, in which no window goes on either.
    private func wait(until done: () -> Bool) async throws {
        var turns = 3000
        while !done(), turns > 0 {
            turns -= 1
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func click(_ window: NSWindow, at point: CGPoint) async throws {
        // Their own times, and no turn of the window's between them, however busy the machine is: a press held for long isn't
        // a click, and a frame can take most of a second to draw without a graphics chip.
        let time = ProcessInfo.processInfo.systemUptime
        for (type, after) in [(NSEvent.EventType.leftMouseDown, 0), (.leftMouseUp, 0.06)] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time + after,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
        hold(0.06)
        try await Task.sleep(for: .milliseconds(60))
    }

    /// Lets the window go on without letting other tests have the main actor, which may keep it for longer than a click lasts.
    private func hold(_ seconds: Double) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    @Test func makesUpdatesAndPlaces() async throws {
        let record = Record(), window = show(Shown(record: record))
        defer { window.close() }
        try await wait { record.updates.contains(0) }
        let content = try #require(record.content)
        #expect(content.entities.count == 1 && content.entities.first === record.box && record.updates.first == 0)
        record.offset = 0.75
        try await wait { record.updates.contains(0.75) }
        #expect(record.box.position.x == 0.75)
        // SwiftUI's points run down from the top left; the view's 200 square, 100 below the window's top.
        let middle = try #require(content.project(point: .zero, to: .local)), above = try #require(content.project(point: SIMD3(0, 0.1, 0), to: .local))
        #expect(abs(middle.x - 100) < 0.01 && abs(middle.y - 100) < 0.01 && above.y < middle.y, "\(middle) \(above)")
        let global = try #require(content.project(point: .zero, to: .global))
        #expect(abs(global.y - 200) < 0.01, "\(global)")
        #expect(content.entity(at: global, in: .global) === nil, "it's been moved off to the side")
        record.offset = 0
        try await wait { record.updates.last == 0 }
        #expect(content.entity(at: global, in: .global) === record.box)
        let ray = try #require(content.ray(through: middle, in: .local, to: .scene))
        #expect((ray.direction - SIMD3(0, 0, -1)).length < 1e-4)
        content.remove(record.box)
        #expect(content.entities.isEmpty)
    }

    @Test func tapsReachEntities() async throws {
        let record = Record(), window = show(Shown(record: record))
        defer { window.close() }
        try await wait { record.updates.contains(0) }
        try await Task.sleep(for: .milliseconds(200))
        // Beside it, then on it, above its middle.
        try await click(window, at: CGPoint(x: 4, y: 4))
        #expect(record.tapped.isEmpty)
        try await click(window, at: CGPoint(x: 100, y: 110))
        try await wait { !record.tapped.isEmpty }
        #expect(record.tapped.count == 1 && record.tapped.first === record.box)
        let place = try #require(record.places.first)
        #expect(abs(place.x) < 0.01 && place.y > 0.05 && abs(place.z) < 0.01, "\(place)")
        // One of its own.
        record.box.components.set(GestureComponent(TapGesture().onEnded { record.own += 1 }))
        try await click(window, at: CGPoint(x: 4, y: 4))
        try await click(window, at: CGPoint(x: 100, y: 110))
        try await wait { record.own > 0 }
        #expect(record.own == 1)
    }

    @Test func animatesAsSwiftUITimesIt() async throws {
        let record = Record(), window = show(Shown(record: record))
        defer { window.close() }
        try await wait { record.updates.contains(0) }
        // SwiftUI times it by the clock, so it's watched without letting other tests have the main thread. A frame that takes
        // longer than it all, as the first can, shows only where it ends: then it's watched again.
        var places: Set<Float> = []
        for _ in 0..<5 where !places.contains(where: { $0 > 0 && $0 < 1 }) {
            record.box.position.y = 0
            var isDone = false
            Entity.animate(.linear(duration: 2)) { record.box.position.y = 1 } completion: { isDone = true }
            #expect(record.box.position.y == 0)
            let end = Date(timeIntervalSinceNow: 30)
            while !isDone, Date() < end {
                hold(0.01)
                places.insert(record.box.position.y)
            }
            try await wait { isDone }
            #expect(isDone && record.box.position.y == 1)
        }
        #expect(places.contains { $0 > 0 && $0 < 1 }, "\(places.sorted())")
    }

    @Test func animatesAtOnceWhenNothingsShown() {
        let entity = Entity()
        var isDone = false
        Entity.animate(.linear(duration: 1)) { entity.position.y = 1 } completion: { isDone = true }
        #expect(entity.position.y == 1 && isDone)
    }

    /// The middle pixel of what's drawn, and the one in its corner.
    private func middleAndCorner(_ pixels: [UInt8], width: Int, height: Int) -> (middle: [UInt8], corner: [UInt8]) {
        let middle = (height / 2 * width + width / 2) * 4
        return (Array(pixels[middle ..< middle + 4]), Array(pixels[0 ..< 4]))
    }

    @Test(.enabled("The display isn't asleep, and Metal draws") { CGDisplayIsAsleep(CGMainDisplayID()) == 0 && MTLCreateSystemDefaultDevice() != nil })
    func drawsIntoTheWindow() async throws {
        let record = Record(), window = show(Shown(record: record))
        defer { window.close() }
        try await wait { record.updates.contains(0) }
        let view = try #require(record.content).model.view
        // The display's own turns make the layer, and draw to it.
        try await wait { view.showing?.metalLayer != nil }
        let layer = try #require(view.showing?.metalLayer)
        #expect(layer.superlayer === view.layer && view.window === window)
        let scale = window.backingScaleFactor
        #expect(!layer.isOpaque && layer.frame == view.bounds && layer.drawableSize == CGSize(width: 200 * scale, height: 200 * scale))
        let frame = try #require(view.snapshot())
        let (middle, corner) = middleAndCorner(frame.pixels, width: frame.width, height: frame.height)
        #expect(middle == [217, 0, 0, 255], "red as RealityKit tones it")
        #expect(corner == [0, 0, 0, 0], "what's behind shows")
    }

    @Test("Frames Metal doesn't draw are shown in a window as images", .enabled("The display isn't asleep") { CGDisplayIsAsleep(CGMainDisplayID()) == 0 })
    func showsImagesInTheWindow() async throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.isBackgroundClear = true
        let anchor = AnchorEntity(world: SIMD3(0, 0, -2))
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1), materials: [UnlitMaterial(color: .red)]))
        view.scene.addAnchor(anchor)
        let window = show(EmptyView())
        defer { window.close() }
        window.contentView = view
        try await wait { view.layer?.contents != nil }
        let contents = try #require(view.layer?.contents), image = contents as! CGImage
        #expect(view.showing?.metalLayer == nil)
        var pixels = [UInt8](repeating: 9, count: 4 * image.width * image.height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: image.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        let (middle, corner) = middleAndCorner(pixels, width: image.width, height: image.height)
        #expect(middle == [217, 0, 0, 255], "red as RealityKit tones it")
        #expect(corner == [0, 0, 0, 0], "what's behind shows")
    }

    // MARK: As on a headset

    @MainActor @Observable final class Labels {
        var text = "One"
        var hasMore = false
        @ObservationIgnored var content: RealityViewContent?
        @ObservationIgnored var found: [ViewAttachmentEntity?] = []
        @ObservationIgnored var updates = 0
        @ObservationIgnored var scene: SceneReality.Scene?
    }

    /// Tells which scene it's in as it's drawn.
    struct SceneReader: View {
        let labels: Labels
        @Environment(\.realityKitScene) private var scene

        var body: some View {
            let _ = labels.scene = scene
            Color.green.frame(width: 136, height: 68)
        }
    }

    struct Labelled: View {
        let labels: Labels

        var body: some View {
            RealityView { content, attachments in
                labels.content = content
                if let label = attachments.entity(for: "label") { content.add(label) }
            } update: { content, attachments in
                labels.updates += 1
                labels.found = ["label", "more", "0", "1", "2"].map { attachments.entity(for: $0) }
            } attachments: {
                Attachment(id: "label") { SceneReader(labels: labels) }
                if labels.hasMore { Attachment(id: "more") { Text(labels.text) } }
                ForEach(0 ..< 2, id: \.self) { index in Attachment(id: "\(index)") { Text("\(index)") } }
            }
        }
    }

    /// What controls on a panel did.
    @MainActor @Observable final class Controls {
        var isOn = false
        var level = 0.5
        var name = ""
        /// How far along the strip the pointer's been dragged, in its points.
        @ObservationIgnored var reached: [CGFloat] = []
        @ObservationIgnored var presses = 0
        @ObservationIgnored var panel: Entity?
        @ObservationIgnored var content: RealityViewCameraContent?
        @ObservationIgnored var isBlocked = false
    }

    struct Panel: View {
        @Bindable var controls: Controls
        @State private var count = 0

        var body: some View {
            VStack(spacing: 0) {
                Button { controls.presses += 1; count += 1 } label: { (count == 0 ? Color.blue : Color.green).frame(width: 100, height: 40) }.buttonStyle(.plain)
                Toggle("On", isOn: $controls.isOn).toggleStyle(.checkbox).frame(width: 100, height: 40)
                Slider(value: $controls.level).frame(width: 100, height: 40)
                TextField("", text: $controls.name).frame(width: 100, height: 40)
            }
        }
    }

    /// As big as the panel of controls, and dragged along all over.
    struct Strip: View {
        let controls: Controls

        var body: some View {
            Color.blue.frame(width: 100, height: 160).gesture(DragGesture(minimumDistance: 0).onChanged { controls.reached.append($0.location.x) })
        }
    }

    struct Panels: View {
        let controls: Controls
        var isStrip = false

        var body: some View {
            RealityView { content in
                let panel = Entity()
                panel.components.set(isStrip ? ViewAttachmentComponent(rootView: Strip(controls: controls)) : ViewAttachmentComponent(rootView: Panel(controls: controls)))
                panel.scale = SIMD3(repeating: 5)
                panel.orientation = Quaternion(angle: 0.5, around: SIMD3(0, 1, 0))
                content.add(panel)
                if controls.isBlocked {
                    let wall = ModelEntity(mesh: .generateBox(size: 0.6), materials: [UnlitMaterial(color: .red)])
                    wall.generateCollisionShapes(recursive: false)
                    wall.position.z = 0.5
                    content.add(wall)
                }
                controls.panel = panel
                controls.content = content
            }
        }
    }

    /// A place of the panel, in its points from its top left, in the window's, which go up.
    private func place(_ x: Float, _ y: Float, on controls: Controls) throws -> CGPoint {
        let panel = try #require(controls.panel), content = try #require(controls.content)
        let size = try #require(panel.components[ViewAttachmentComponent.self]).bounds.extents * 1360
        let point = panel.convert(position: SIMD3(x - size.x / 2, size.y / 2 - y, 0) / 1360, to: nil)
        let seen = try #require(content.project(point: point, to: .global))
        return CGPoint(x: seen.x, y: 300 - seen.y)
    }

    /// Presses at the first point and drags through the rest, telling after each event. The app's given them as its loop
    /// would give them, for what watches events to hear of them. They aren't put in its queue: once that's been read, any
    /// event of the machine's stops the main run loop, which ends the tests as if they'd passed.
    private func drag(_ window: NSWindow, through points: [CGPoint], after: () -> Void = {}) throws {
        let first = try #require(points.first), last = try #require(points.last)
        for (type, point) in [(.leftMouseDown, first)] + points.dropFirst().map { (.leftMouseDragged, $0) } + [(.leftMouseUp, last)] as [(NSEvent.EventType, CGPoint)] {
            NSApp.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            hold(0.06)
            after()
        }
    }

    /// Whether what's at a point of a window follows the mouse by the events the window's sent. SwiftUI's own views do, but
    /// before macOS 27 AppKit's controls don't, nor since where they're told not to: running the tests with
    /// `-NSControlPrefersGestureRecognizerTracking NO` tries that there.
    private func isSentDrags(_ window: NSWindow, at point: CGPoint) -> Bool {
        guard window.contentView?.hitTest(point) is NSControl else { return true }
        guard #available(macOS 27, *) else { return false }
        let key = "NSControlPrefersGestureRecognizerTracking"
        return UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key)
    }

    /// The mouse, for a control that takes its events from the app itself for as long as it's pressed: it asks whether the
    /// mouse's button is down, then for one event after another until it's let go. They're answered here, as the app's own
    /// queue can't be read in tests.
    @MainActor private enum Tracked {
        static var events: [NSEvent] = []
        static var pointer = CGPoint.zero
        static var isPressed = false

        /// The next event, once the run loop's had a turn in the mode it's awaited in, as it has where the app waits for one.
        static func next(in mode: String) -> NSEvent? {
            let event = events.count > 1 ? events.removeFirst() : events.first
            (pointer, isPressed) = (event?.locationInWindow ?? pointer, event?.type != .leftMouseUp)
            RunLoop.current.run(mode: RunLoop.Mode(mode), before: Date(timeIntervalSinceNow: 0.06))
            return event
        }

        static func drag(_ window: NSWindow, through points: [CGPoint]) throws {
            let first = try #require(points.first), last = try #require(points.last)
            func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            events = try points.dropFirst().map { try event(.leftMouseDragged, $0) } + [event(.leftMouseUp, last)]
            (pointer, isPressed) = (first, true)
            let buttons: @convention(block) (AnyObject) -> Int = { _ in MainActor.assumeIsolated { isPressed ? 1 : 0 } }
            let location: @convention(block) (AnyObject) -> CGPoint = { _ in MainActor.assumeIsolated { pointer } }
            let next: @convention(block) (AnyObject, UInt64, NSDate?, NSString, Bool) -> NSEvent? = { _, _, limit, mode, _ in
                // It's also asked, without waiting, for what came while it was busy: nothing has.
                guard let limit, limit.timeIntervalSinceNow > 0 else { return nil }
                nonisolated(unsafe) var event: NSEvent?
                let mode = mode as String
                MainActor.assumeIsolated { event = Self.next(in: mode) }
                return event
            }
            let answers = try [
                (#require(class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.pressedMouseButtons))), imp_implementationWithBlock(buttons)),
                (#require(class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.mouseLocationOutsideOfEventStream))), imp_implementationWithBlock(location)),
                (#require(class_getInstanceMethod(NSApplication.self, #selector(NSApplication.nextEvent(matching:until:inMode:dequeue:)))), imp_implementationWithBlock(next)),
            ].map { ($0, $1, method_setImplementation($0, $1)) }
            defer {
                for (method, answer, own) in answers {
                    method_setImplementation(method, own)
                    imp_removeBlock(answer)
                }
                events = []
            }
            NSApp.sendEvent(try event(.leftMouseDown, first))
        }
    }

    @Test func controlsOnPanelsWork() async throws {
        let controls = Controls(), window = show(Panels(controls: controls))
        defer { window.close() }
        try await wait { (controls.panel?.components[ViewAttachmentComponent.self]?.bounds.extents.x ?? 0) > 0 }
        try await Task.sleep(for: .milliseconds(300))
        let panel = try #require(controls.panel)
        let size = try #require(panel.components[ViewAttachmentComponent.self]).bounds.extents * 1360
        #expect(abs(size.x - 100) < 1 && abs(size.y - 160) < 1, "\(size)")
        func center() -> SIMD4<Float>? {
            (panel.components[ViewAttachmentComponent.self]?.panel.model()?.materials.first as? UnlitMaterial)?.color.texture?.resource.pixel(0.5, 0.125)
        }
        #expect(try #require(center()).z > 0.8)
        try await click(window, at: place(10, 10, on: controls))
        try await wait { controls.presses > 0 }
        #expect(controls.presses == 1)
        // Its own state goes on, and shows.
        try await wait { (center()?.z ?? 1) < 0.5 }
        #expect(try #require(center()).y > 0.5)
        try await click(window, at: place(35, 60, on: controls))
        try await wait { controls.isOn }
        #expect(controls.isOn)
        // A slider's dragged as far as the pointer goes, however it follows the mouse.
        let from = try place(50, 100, on: controls), to = try place(85, 100, on: controls)
        let along = [from, CGPoint(x: (from.x + to.x) / 2, y: from.y), to]
        if isSentDrags(window, at: from) { try drag(window, through: along) } else { try Tracked.drag(window, through: along) }
        try await wait { controls.level > 0.7 }
        #expect(controls.level > 0.85 && controls.level < 1, "\(controls.level)")
        // It goes to where it's pressed, away from its knob: one that's still on its way is picked up where it is.
        try await click(window, at: place(15, 100, on: controls))
        try await wait { controls.level < 0.3 }
        #expect(controls.level > 0 && controls.level < 0.15, "\(controls.level)")
        #expect(controls.presses == 1)
    }

    /// The panel's turned, and nearer than its size, so its points aren't the window's.
    @Test func dragsOnPanelsAreFollowed() async throws {
        let controls = Controls(), window = show(Panels(controls: controls, isStrip: true))
        defer { window.close() }
        try await wait { (controls.panel?.components[ViewAttachmentComponent.self]?.bounds.extents.x ?? 0) > 0 }
        try await Task.sleep(for: .milliseconds(300))
        let along: [Float] = [10, 50, 90, 30], points = try along.map { try place($0, 100, on: controls) }
        try drag(window, through: points)
        try await wait { controls.reached.count >= along.count }
        let reached = controls.reached
        #expect(reached.count == along.count && zip(reached, along).allSatisfy { abs($0 - CGFloat($1)) < 1 }, "\(reached), through \(points)")
    }

    @Test func panelsBehindThingsAreNotPressed() async throws {
        let controls = Controls()
        controls.isBlocked = true
        let window = show(Panels(controls: controls))
        defer { window.close() }
        try await wait { (controls.panel?.components[ViewAttachmentComponent.self]?.bounds.extents.x ?? 0) > 0 }
        try await Task.sleep(for: .milliseconds(300))
        let panel = try #require(controls.panel), content = try #require(controls.content)
        let point = try #require(content.project(point: panel.convert(position: SIMD3(0, 60, 0) / 1360, to: nil), to: .global))
        try await click(window, at: CGPoint(x: point.x, y: 300 - point.y))
        try await Task.sleep(for: .milliseconds(200))
        #expect(controls.presses == 0)
    }

    @Test func showsAttachmentsAmongEntities() async throws {
        let labels = Labels(), window = show(Labelled(labels: labels))
        defer { window.close() }
        try await wait { labels.updates > 0 }
        let content = try #require(labels.content), label = try #require(labels.found[0])
        #expect(labels.found.map { $0 != nil } == [true, false, true, true, false])
        #expect(content.entities.first === label && label.attachment.id == AnyHashable("label"))
        // A tenth of a metre, at 1360 points to one.
        #expect(abs(label.attachment.bounds.extents.x - 0.1) < 1e-3 && abs(label.attachment.bounds.extents.y - 0.05) < 1e-3)
        #expect(labels.scene === content.model.view.scene)
        labels.hasMore = true
        try await wait { labels.found[1] != nil }
        #expect(labels.found[0] === label && labels.found[1] != nil)
        let more = try #require(labels.found[1]), width = more.attachment.bounds.extents.x
        content.add(more)
        labels.text = "Longer than one"
        try await wait { more.attachment.bounds.extents.x > width }
        #expect(more.attachment.bounds.extents.x > width * 1.5)
        labels.hasMore = false
        try await wait { labels.found[1] == nil }
        #expect(labels.found[1] == nil && more.scene == nil)
    }

    @Test func convertsBetweenViewsAndEntities() async throws {
        let labels = Labels(), window = show(Labelled(labels: labels))
        defer { window.close() }
        try await wait { labels.updates > 0 }
        let content = try #require(labels.content), entity = Entity()
        entity.position = SIMD3(0.1, 0, 0)
        entity.scale = SIMD3(repeating: 2)
        content.add(entity)
        // The window's 200 by 300.
        let middle = content.convert(point: .zero, from: .scene, to: .local)
        #expect(middle.isApproximatelyEqual(to: Point3D(x: 100, y: 150, z: 0)))
        #expect(content.convert(point: SIMD3(0, 0.1, 0), from: entity, to: .local).isApproximatelyEqual(to: Point3D(x: 236, y: -122, z: 0), tolerance: 1e-3))
        #expect((content.convert(Point3D(x: 236, y: -122, z: 0), from: .local, to: entity) - SIMD3(0, 0.1, 0)).length < 1e-5)
        #expect((content.convert(Vector3D(x: 0, y: 1360, z: 0), from: .local, to: .scene) - SIMD3(0, -1, 0)).length < 1e-5)
        #expect((content.convert(Size3D(width: 1360, height: 2720, depth: 0), from: .local, to: entity) - SIMD3(0.5, 1, 0)).length < 1e-5)
        let box = content.convert(boundingBox: BoundingBox(min: .zero, max: SIMD3(0.1, 0.1, 0.1)), from: .scene, to: .local)
        #expect(box.min.isApproximatelyEqual(to: Point3D(x: 100, y: 14, z: 0), tolerance: 1e-3)
            && box.max.isApproximatelyEqual(to: Point3D(x: 236, y: 150, z: 136), tolerance: 1e-3), "\(box)")
        // Clockwise as it's seen, on both sides.
        let turn = content.convert(Rotation3D(angle: .degrees(90), axis: .z), from: .local, to: .scene)
        #expect((turn.act(SIMD3(1, 0, 0)) - SIMD3(0, -1, 0)).length < 1e-5)
        let whole = content.convert(transform: Transform(translation: SIMD3(0.1, 0, 0)), from: .scene, to: .local)
        #expect(whole.isApproximatelyEqual(to: AffineTransform3D(translation: Vector3D(x: 236, y: 150, z: 0)), tolerance: 1e-3), "\(whole)")
        #expect((content.convert(whole, from: .local, to: .scene).translation - SIMD3(0.1, 0, 0)).length < 1e-5)
        let turned = Transform(scale: SIMD3(2, 2, 2), rotation: Quaternion(angle: .pi / 3, around: SIMD3(0, 0, 1)), translation: SIMD3(0.1, 0.2, 0.3))
        let points = content.convert(transform: turned, from: .scene, to: .local), again = content.convert(points, from: .local, to: .scene)
        #expect((again.scale - turned.scale).length < 1e-4 && (again.rotation.act(SIMD3(1, 0, 0)) - turned.rotation.act(SIMD3(1, 0, 0))).length < 1e-4
            && (again.translation - turned.translation).length < 1e-5, "\(again)")
        // Anticlockwise where y runs up is the other way about where it runs down.
        let across = Vector3D(x: 1, y: 0, z: 0).applying(points)
        #expect(abs(across.x - 1) < 1e-4 && abs(across.y + 3.squareRoot()) < 1e-4 && abs(across.z) < 1e-4, "\(across)")
        // It's where it's seen, too, in the plane that's the view's.
        let seen = try #require(content.model.project(SIMD3(0.05, 0.05, 0), to: .local))
        #expect(abs(seen.x - 168) < 0.1 && abs(seen.y - 82) < 0.1, "\(seen)")
    }

    @Test func presentsPopovers() async throws {
        let labels = Labels(), window = show(Labelled(labels: labels))
        defer { window.close() }
        try await wait { labels.updates > 0 }
        let content = try #require(labels.content), entity = Entity(), count = NSApplication.shared.windows.filter(\.isVisible).count
        content.add(entity)
        entity.components.set(PresentationComponent(configuration: .popover(arrowEdge: .bottom), content: Text("Hello").padding()))
        try await wait { NSApplication.shared.windows.filter(\.isVisible).count > count }
        #expect(NSApplication.shared.windows.filter(\.isVisible).count == count + 1)
        entity.components[PresentationComponent.self]?.isPresented = false
        try await wait { NSApplication.shared.windows.filter(\.isVisible).count == count }
        #expect(NSApplication.shared.windows.filter(\.isVisible).count == count && entity.components[PresentationComponent.self]?.isPresented == false)
    }

    private func drag(_ window: NSWindow, from start: CGPoint, to end: CGPoint) throws {
        let points = [start] + (1 ... 5).map { CGPoint(x: start.x + (end.x - start.x) * Double($0) / 5, y: start.y + (end.y - start.y) * Double($0) / 5) } + [end]
        for (index, point) in points.enumerated() {
            let type: NSEvent.EventType = index == 0 ? .leftMouseDown : index == points.count - 1 ? .leftMouseUp : .leftMouseDragged
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            hold(0.03)
        }
    }

    @Test(arguments: [true, false]) func entitiesArePickedUp(stays: Bool) async throws {
        let record = Record(), window = show(Shown(record: record))
        defer { window.close() }
        try await wait { record.updates.contains(0) }
        try await Task.sleep(for: .milliseconds(200))
        var component = ManipulationComponent(), told: [String] = [], farthest: Float = 0
        component.releaseBehavior = stays ? .stay : .reset
        record.box.components.set(component)
        let scene = try #require(record.box.scene)
        let hearing: [any Cancellable] = [
            scene.subscribe(to: ManipulationEvents.WillBegin.self) { told.append("begin \($0.inputDeviceSet.map(\.kind))") },
            scene.subscribe(to: ManipulationEvents.DidUpdateTransform.self) { event in
                farthest = max(farthest, event.entity.position.x)
                if told.last != "update" { told.append("update") }
            },
            scene.subscribe(to: ManipulationEvents.WillRelease.self) { told.append("release \($0.wasCancelled)") },
            scene.subscribe(to: ManipulationEvents.WillEnd.self) { _ in told.append("end") },
        ]
        try drag(window, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 140, y: 100))
        // As the display would, which may be asleep.
        var time = 1e6
        try await wait {
            time += 0.05
            record.content?.model.view.update(atTime: time)
            return told.last == "end"
        }
        #expect(told == ["begin [SceneReality.ManipulationComponent.InputDevice.Kind.pointer]", "update", "release false", "end"], "\(told)")
        // A fifth of the view, at its front, 1.5 m away.
        #expect(abs(farthest - 0.4 * 1.5 * tan(.pi / 6)) < 0.03, "\(farthest)")
        #expect(abs(record.box.position.x - (stays ? farthest : 0)) < 1e-3 && abs(record.box.position.z) < 1e-4)
        for subscription in hearing { subscription.cancel() }
    }

    @Test func dynamicsLimitManipulation() async throws {
        let record = Record(), window = show(Shown(record: record))
        defer { window.close() }
        try await wait { record.updates.contains(0) }
        let model = try #require(record.content).model
        var component = ManipulationComponent()
        component.releaseBehavior = .stay
        record.box.components.set(component)
        model.pointerMoved(to: CGPoint(x: 100, y: 100))
        model.manipulate(turning: .degrees(90), at: CGPoint(x: 100, y: 100))
        model.manipulate(scaling: 2, at: CGPoint(x: 100, y: 100))
        #expect(record.box.scale == SIMD3(repeating: 2) && (record.box.orientation.act(SIMD3(1, 0, 0)) - SIMD3(0, -1, 0)).length < 1e-4)
        component.dynamics.scalingBehavior = .none
        component.dynamics.translationBehavior = .none
        record.box.components.set(component)
        model.manipulate(scaling: 3, at: CGPoint(x: 100, y: 100))
        model.manipulate(dragging: CGPoint(x: 150, y: 100), from: CGPoint(x: 100, y: 100))
        #expect(record.box.scale == SIMD3(repeating: 2) && record.box.position == .zero)
        for kind in [Manipulation.Kind.turn, .size, .drag] {
            #expect(model.manipulation != nil)
            model.endManipulation(kind, wasCancelled: false)
        }
        #expect(model.manipulation == nil)
    }

    @Test func modelsAreShownAtTheirSize() async throws {
        let url = try #require(Bundle.module.url(forResource: "hierarchy.usda", withExtension: nil, subdirectory: "Fixtures"))
        let asset = try await Model3DAsset(url: url)
        #expect(asset.availableAnimations.isEmpty && asset.selectedAnimation == nil && asset.animationPlaybackController == nil)
        var size = CGSize.zero, phases: [String] = []
        let extents = asset.entity.visualBounds(relativeTo: nil).extents
        asset.entity.scale = SIMD3(repeating: 0.1 / max(extents.x, extents.y))
        let shown = asset.entity.visualBounds(relativeTo: nil).extents
        let window = show(VStack {
            Model3D(asset: asset).onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            Model3D(url: url) { phase in
                let _ = phases.append(phase.model != nil ? "success" : phase.error != nil ? "failure" : "empty")
                if let model = phase.model { model.resizable() }
            }
            Model3D(url: url.appendingPathExtension("not")) { phase in
                let _ = phase.error.map { _ in phases.append("missing") }
            }
            Model3D(url: url) { $0 } placeholder: { ProgressView() }
        })
        defer { window.close() }
        try await wait { size != .zero && phases.contains("success") && phases.contains("missing") }
        #expect(abs(size.width - CGFloat(shown.x) * 1360) < 1 && abs(size.height - CGFloat(shown.y) * 1360) < 1, "\(size) \(shown)")
        #expect(phases.first == "empty" && phases.contains("success") && phases.contains("missing"))
        #expect(asset.entity.scene != nil)
    }

    @Test func assetsPlayTheirAnimations() async throws {
        let url = try #require(Bundle.module.url(forResource: "skinning.usda", withExtension: nil, subdirectory: "Fixtures"))
        let asset = try await Model3DAsset(url: url), animation = try #require(asset.availableAnimations.first)
        let window = show(Model3D(asset: asset) { $0.resizable() })
        defer { window.close() }
        try await wait { asset.entity.scene != nil }
        asset.selectedAnimation = animation
        let controller = try #require(asset.animationPlaybackController)
        #expect(controller.isPlaying && asset.selectedAnimation?.id == animation.id && !animation.path.isEmpty)
        asset.selectedAnimation = nil
        #expect(controller.isStopped && asset.animationPlaybackController == nil)
    }
}
private extension TextureResource {

    /// A colour, at a part of its width and height from its top left.
    func pixel(_ x: Float, _ y: Float) -> SIMD4<Float> {
        let at = Int(y * Float(image.height)) * image.bytesPerRow + Int(x * Float(image.width)) * 4
        return SIMD4(Float(image.pixels[at]), Float(image.pixels[at + 1]), Float(image.pixels[at + 2]), Float(image.pixels[at + 3])) / 255
    }
}
#endif

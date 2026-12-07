import ArgumentParser
import Foundation
import SceneCore
import SceneFormats
import SceneReality
import SceneSDL
import SDL3Swift
import UnderwaterScene

// An underwater scene drawn by SceneReality in a window: fish school, seaweed sways, and an octopus hides when
// startled.
//
//   drag        look round
//   wheel       move nearer or further
//   click       startle the fish, or the octopus when it's clicked
//   space       pause
//   Esc         quit
//
// Usage: reality-underwater [--es] [--procedural | --models <folder>] [--frames <n>]
//                           [--snapshot <path> [--time <seconds>] [--startle <seconds>]]

@main
struct RealityUnderwater: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reality-underwater",
        abstract: "An underwater scene drawn by SceneReality in a window.",
        discussion: """
        Drag to look round, wheel to move nearer or further, click to startle the fish or the octopus; space pauses,
        Esc quits.
        """
    )

    @Flag(name: .customLong("es"), help: "Use OpenGL ES 3.0 instead of OpenGL 3.3 Core.")
    var openGLES = false

    @Option(help: "Quit after this many frames.")
    var frames: Int?

    @Option(help: ArgumentHelp("Draw one frame offscreen, save it as a PNG, and quit.", valueName: "path"))
    var snapshot: String?

    @Option(help: "With --snapshot, the scene's time to draw, in seconds.")
    var time: Double = 4

    @Option(help: "With --snapshot, the image's width.")
    var size: Int = 960

    @Option(help: ArgumentHelp("With --snapshot, startle the octopus this many seconds in.", valueName: "seconds"))
    var startle: Double?

    @Flag(help: "Draw the fish, octopus and rocks made in code instead of the USDZ models.")
    var procedural = false

    @Option(help: ArgumentHelp("Read Fish.usdz, Octopus.usdz, Rock.usdz and Coral.usdz from a folder.", valueName: "folder"))
    var models: String?

    func run() throws {
        let profile: SDLRenderBackend.Profile = openGLES ? .es : .core
        let models: UnderwaterModels = procedural ? .procedural
            : self.models.map { .files(URL(fileURLWithPath: $0, isDirectory: true)) } ?? .bundled
        do {
            try MainActor.assumeIsolated {
                if let snapshot {
                    try drawSnapshot(to: snapshot, time: time, size: size, startle: startle, models: models, profile: profile)
                } else {
                    try runWindow(profile: profile, models: models, frameLimit: frames)
                }
            }
        } catch {
            print("reality-underwater: \(error)")
            Foundation.exit(1)
        }
    }
}

/// Draws the scene offscreen at a time, stepping up to it a frame at a time so the fish have swum, and writes a PNG.
@MainActor
func drawSnapshot(to path: String, time: Double, size: Int, startle: Double?, models: UnderwaterModels,
                  profile: SDLRenderBackend.Profile) throws {
    try SDL.initialize(subSystems: [.video])
    defer { SDL.quit() }
    let backend = try SDLOffscreenRenderBackend(profile: profile)
    let height = size * 9 / 16
    let view = ARView(frame: CGRect(x: 0, y: 0, width: size, height: height), backend: backend)
    let scene = try UnderwaterScene(in: view, models: models)
    let steps = max(Int(time * 30), 1)
    var image: ImageBuffer?
    for step in 0...steps {
        let now = time * Double(step) / Double(steps)
        if let startle, now >= startle, now - startle < time / Double(steps) {
            scene.scare(at: scene.octopus.position(relativeTo: nil))
        }
        if step < steps { view.update(atTime: now) } else { image = view.renderFrame(atTime: now) }
    }
    for (_, error) in backend.renderer.shaderModifierErrors { print("reality-underwater: shader: \(error)") }
    for (_, error) in backend.renderer.postProcessErrors { print("reality-underwater: water pass: \(error)") }
    guard let image else {
        print("reality-underwater: no frame was drawn")
        Foundation.exit(1)
    }
    try Data(PNGEncoder.encode(image)).write(to: URL(fileURLWithPath: path))
}

/// Opens a window and draws the scene into it each frame until it's closed.
@MainActor
func runWindow(profile: SDLRenderBackend.Profile, models: UnderwaterModels, frameLimit: Int?) throws {
    try SDL.initialize(subSystems: [.video, .events])
    defer { SDL.quit() }
    let backend = try SDLRenderBackend(title: "Underwater - SceneReality", width: 1280, height: 720, profile: profile)
    let view = ARView(frame: .zero, backend: backend)
    func fitView() {
        let points = backend.window.size
        let pixels = backend.window.drawableSize
        view.frame = CGRect(x: 0, y: 0, width: points.width, height: points.height)
        view.contentScaleFactor = points.width > 0 ? CGFloat(pixels.width) / CGFloat(points.width) : 1
    }
    fitView()
    let scene = try UnderwaterScene(in: view, models: models)
    var reportedErrors = false
    print("Drag: look round; wheel: nearer/further; click: startle; space: pause; Esc: quit")

    let clock = ContinuousClock()
    let start = clock.now
    var pausedTime: Double = 0
    var pausedAt: Double?
    var lastInput = -10.0
    var pressedAt: (x: Float, y: Float)?
    var dragged = false
    var frames = 0
    func seconds() -> Double {
        let elapsed = clock.now - start
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }
    running: while frameLimit.map({ frames < $0 }) ?? true {
        while let event = SDL.pollEvent() {
            switch event {
            case .quit, .window(_, .closeRequested):
                break running
            case .window(_, .resized), .window(_, .pixelSizeChanged):
                fitView()
            case let .mouseButtonDown(_, _, .left, _, x, y):
                pressedAt = (x, y)
                dragged = false
            case let .mouseMotion(_, _, _, x, y, dx, dy):
                guard let pressed = pressedAt else { continue }
                if abs(x - pressed.x) + abs(y - pressed.y) > 4 { dragged = true }
                guard dragged else { continue }
                var orbit = scene.orbit
                orbit.yaw -= dx * 0.005
                orbit.pitch = min(max(orbit.pitch + dy * 0.004, -0.15), 1.2)
                scene.orbit = orbit
                lastInput = seconds()
            case let .mouseButtonUp(_, _, .left, _, x, y):
                if pressedAt != nil, !dragged {
                    scene.scare(through: CGPoint(x: CGFloat(x), y: CGFloat(y)), in: view)
                }
                pressedAt = nil
            case let .mouseWheel(_, _, _, y, isFlipped, _, _):
                var orbit = scene.orbit
                orbit.distance = min(max(orbit.distance * pow(0.9, isFlipped ? -y : y), 1.5), 14)
                scene.orbit = orbit
                lastInput = seconds()
            case let .keyDown(_, _, keycode, _, isRepeat) where !isRepeat:
                switch keycode {
                case .escape:
                    break running
                case .space:
                    if let paused = pausedAt {
                        pausedTime += seconds() - paused
                        pausedAt = nil
                    } else {
                        pausedAt = seconds()
                    }
                default:
                    break
                }
            default:
                break
            }
        }
        let now = seconds()
        let sceneTime = (pausedAt ?? now) - pausedTime
        // Drift slowly round the scene while nobody is steering.
        if now - lastInput > 4, pausedAt == nil {
            var orbit = scene.orbit
            orbit.yaw += 0.0015
            scene.orbit = orbit
        }
        do {
            try view.drawFrame(atTime: sceneTime)
        } catch .targetUnavailable {
            // Minimized: nothing to draw into.
            SDL.delay(nanoseconds: 16_000_000)
        }
        if !reportedErrors {
            reportedErrors = true
            for (_, error) in backend.renderer.shaderModifierErrors { print("reality-underwater: shader: \(error)") }
            for (_, error) in backend.renderer.postProcessErrors { print("reality-underwater: water pass: \(error)") }
        }
        frames += 1
    }
}

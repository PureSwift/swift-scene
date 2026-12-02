import Foundation
import SceneCore
import SceneGraph

/// How many samples a renderer takes per pixel, to smooth edges.
public enum SCNAntialiasingMode: UInt, Sendable {
    case none
    case multisampling2X
    case multisampling4X
    case multisampling8X
    case multisampling16X

    /// Samples per pixel.
    public var sampleCount: Int {
        switch self {
        case .none: 1
        case .multisampling2X: 2
        case .multisampling4X: 4
        case .multisampling8X: 8
        case .multisampling16X: 16
        }
    }
}

/// What SceneKit's renderers have in common: `SCNView` and `SCNRenderer`.
///
/// Hit testing and point projection aren't here yet.
public protocol SCNSceneRenderer: AnyObject {

    var scene: SCNScene? { get set }

    /// The node seen from; the scene's first camera when nil.
    var pointOfView: SCNNode? { get set }

    /// Seconds the scene has run. It can be moved forward, not back.
    var sceneTime: TimeInterval { get set }

    /// Whether the scene moves on each frame: its animations, actions, constraints and particles.
    var isPlaying: Bool { get set }

    /// Kept, but scene time doesn't loop yet.
    var loops: Bool { get set }

    /// Lights a scene that has no lights from the point of view.
    var autoenablesDefaultLighting: Bool { get set }

    /// Kept, but not drawn.
    var isJitteringEnabled: Bool { get set }

    /// Kept, but not drawn.
    var showsStatistics: Bool { get set }

    var delegate: (any SCNSceneRendererDelegate)? { get set }
}

/// Called at each step of a renderer's frame, in this order: update, animations applied, physics simulated,
/// constraints applied, then before and after the scene is drawn. All of them are optional.
///
/// SceneGraph moves animations, actions, constraints and particles on in one step, so the three middle calls come
/// one after another, once the scene has moved on.
public protocol SCNSceneRendererDelegate: AnyObject {

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval)

    func renderer(_ renderer: any SCNSceneRenderer, didApplyAnimationsAtTime time: TimeInterval)

    func renderer(_ renderer: any SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval)

    func renderer(_ renderer: any SCNSceneRenderer, didApplyConstraintsAtTime time: TimeInterval)

    func renderer(_ renderer: any SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval)

    func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval)
}

public extension SCNSceneRendererDelegate {

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {}

    func renderer(_ renderer: any SCNSceneRenderer, didApplyAnimationsAtTime time: TimeInterval) {}

    func renderer(_ renderer: any SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {}

    func renderer(_ renderer: any SCNSceneRenderer, didApplyConstraintsAtTime time: TimeInterval) {}

    func renderer(_ renderer: any SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {}

    func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {}
}

/// Draws SceneGraph frames with whichever backend a renderer was given: into the backend's own target, or read back
/// when the backend can.
final class SCNFrameDrawer {

    private let draw: (Scene, Node?, Bool, RenderTargetDescriptor) throws(RenderError) -> Void

    private let read: ((Scene, Node?, Bool, RenderTargetDescriptor) throws(RenderError) -> ImageBuffer)?

    init<Backend: RenderBackend>(_ backend: Backend) {
        let renderer = SceneRenderer(backend: backend)
        draw = { scene, pointOfView, lighting, target throws(RenderError) in
            renderer.scene = scene
            renderer.pointOfView = pointOfView
            renderer.autoenablesDefaultLighting = lighting
            try renderer.render(target: target)
        }
        read = nil
    }

    init<Backend: SnapshotRenderBackend>(_ backend: Backend) {
        let renderer = SceneRenderer(backend: backend)
        func prepare(_ scene: Scene, _ pointOfView: Node?, _ lighting: Bool) {
            renderer.scene = scene
            renderer.pointOfView = pointOfView
            renderer.autoenablesDefaultLighting = lighting
        }
        draw = { scene, pointOfView, lighting, target throws(RenderError) in
            prepare(scene, pointOfView, lighting)
            try renderer.render(target: target)
        }
        read = { scene, pointOfView, lighting, target throws(RenderError) in
            prepare(scene, pointOfView, lighting)
            var commands = try backend.beginFrame(target: target)
            renderer.encode(scene, target: target, into: &commands)
            return try backend.snapshot(commands)
        }
    }

    var canRead: Bool { read != nil }

    func draw(_ scene: Scene, pointOfView: Node?, autoenablesDefaultLighting: Bool, target: RenderTargetDescriptor) throws(RenderError) {
        try draw(scene, pointOfView, autoenablesDefaultLighting, target)
    }

    /// The frame's pixels, rows from the top; nil when the backend can't read them back.
    func read(_ scene: Scene, pointOfView: Node?, autoenablesDefaultLighting: Bool, target: RenderTargetDescriptor) throws(RenderError) -> ImageBuffer? {
        guard let read else { return nil }
        return try read(scene, pointOfView, autoenablesDefaultLighting, target)
    }
}

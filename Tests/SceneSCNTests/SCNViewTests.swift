import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneGraph

/// SceneKit's frame loop, as Patchwork Dispatch's board drives it: drawn with a backend that draws nothing.
@Suite struct SCNViewTests {

    /// Writes down each delegate call.
    private final class Recorder: SCNSceneRendererDelegate {
        var calls: [String] = []
        weak var expectedRenderer: (any SCNSceneRenderer)?
        var sawExpectedRenderer = true
        var onUpdate: ((TimeInterval) -> Void)?

        private func note(_ name: String, _ renderer: any SCNSceneRenderer) {
            calls.append(name)
            if let expectedRenderer, renderer !== expectedRenderer { sawExpectedRenderer = false }
        }

        func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
            note("update", renderer)
            onUpdate?(time)
        }
        func renderer(_ renderer: any SCNSceneRenderer, didApplyAnimationsAtTime time: TimeInterval) { note("animations", renderer) }
        func renderer(_ renderer: any SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) { note("physics", renderer) }
        func renderer(_ renderer: any SCNSceneRenderer, didApplyConstraintsAtTime time: TimeInterval) { note("constraints", renderer) }
        func renderer(_ renderer: any SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) { note("willRender", renderer) }
        func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) { note("didRender", renderer) }
    }

    private func headlessView() -> (SCNView, HeadlessRenderBackend) {
        let backend = HeadlessRenderBackend()
        let view = SCNView(frame: CGRect(x: 0, y: 0, width: 32, height: 16), renderer: SCNRenderer(backend: backend))
        view.scene = SCNScene()
        return (view, backend)
    }

    @Test func delegateHearsEachStepInSceneKitsOrder() {
        let (view, backend) = headlessView()
        let recorder = Recorder()
        recorder.expectedRenderer = view
        view.delegate = recorder
        _ = view.renderFrame(atTime: 10)
        #expect(recorder.calls == ["update", "animations", "physics", "constraints", "willRender", "didRender"])
        // The view, not its renderer, is who the delegate hears from.
        #expect(recorder.sawExpectedRenderer)
        #expect(backend.frameCount == 1)
    }

    @Test func playingMovesTheSceneOnByTheTimeBetweenFrames() {
        let (view, _) = headlessView()
        view.isPlaying = true
        _ = view.renderFrame(atTime: 100)
        #expect(view.sceneTime == 0)
        _ = view.renderFrame(atTime: 100.25)
        _ = view.renderFrame(atTime: 100.5)
        #expect(abs(view.sceneTime - 0.5) < 1e-9)
    }

    @Test func pausedScenesHoldStillButStillUpdateTheDelegate() {
        let (view, _) = headlessView()
        let recorder = Recorder()
        var times: [TimeInterval] = []
        recorder.onUpdate = { times.append($0) }
        view.delegate = recorder
        _ = view.renderFrame(atTime: 1)
        _ = view.renderFrame(atTime: 2)
        #expect(view.sceneTime == 0)
        #expect(times == [1, 2])
    }

    @Test func theDelegatesChangesAreInTheFrameItUpdates() {
        let (view, backend) = headlessView()
        let node = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
        view.scene?.rootNode.addChildNode(node)
        // Moved each frame, as the game moves its board in its display link.
        let recorder = Recorder()
        recorder.onUpdate = { time in node.simdPosition = SIMD3(Float(time), 0, 0) }
        view.delegate = recorder
        _ = view.renderFrame(atTime: 3)
        #expect(backend.lastFrame?.drawCalls.first?.worldTransform.translation.x == 3)
    }

    @Test func particlesEmitWhilePlaying() {
        let (view, _) = headlessView()
        let node = SCNNode()
        let system = SCNParticleSystem()
        system.birthRate = 20
        node.addParticleSystem(system)
        view.scene?.rootNode.addChildNode(node)
        _ = view.renderFrame(atTime: 0)
        _ = view.renderFrame(atTime: 0.5)
        #expect(node.sceneGraphNode.particles(of: system.sceneGraphParticleSystem).isEmpty)
        view.isPlaying = true
        _ = view.renderFrame(atTime: 1)
        #expect(!node.sceneGraphNode.particles(of: system.sceneGraphParticleSystem).isEmpty)
    }

    @Test func sceneTimeMovesForwardOnly() {
        let (view, _) = headlessView()
        view.sceneTime = 2
        #expect(abs(view.sceneTime - 2) < 1e-9)
        view.sceneTime = 1
        #expect(abs(view.sceneTime - 2) < 1e-9)
    }

    @Test func framesAreNeededWhilePlayingOrAfterAChange() {
        let (view, _) = headlessView()
        #expect(view.needsFrame)
        _ = view.renderFrame(atTime: 0)
        #expect(!view.needsFrame)
        view.pointOfView = SCNNode()
        #expect(view.needsFrame)
        _ = view.renderFrame(atTime: 0)
        view.isPlaying = true
        #expect(view.needsFrame)
        view.isPlaying = false
        view.rendersContinuously = true
        #expect(view.needsFrame)
    }

    @Test func framesAreTheDrawableSizeWithTheViewsSamplesAndBackground() throws {
        let (view, backend) = headlessView()
        view.contentScaleFactor = 2
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = SIMD4<Float>(1, 0, 0, 1)
        _ = view.renderFrame(atTime: 0)
        let target = try #require(backend.lastFrame?.target)
        #expect(target.width == 64 && target.height == 32)
        #expect(target.sampleCount == 4)
        #expect(target.clearColor == SIMD4(1, 0, 0, 1))
        // The scene's own background wins.
        view.scene?.background.contents = SIMD4<Float>(0, 0, 1, 1)
        _ = view.renderFrame(atTime: 0)
        #expect(backend.lastFrame?.target.clearColor == SIMD4(0, 0, 1, 1))
    }

    @Test func aViewWithNoSizeDrawsNothing() {
        let backend = HeadlessRenderBackend()
        let view = SCNView(frame: .zero, renderer: SCNRenderer(backend: backend))
        view.scene = SCNScene()
        #expect(view.renderFrame(atTime: 0) == nil)
        #expect(backend.frameCount == 0)
    }

    @Test func antialiasingModesCountTheirSamples() {
        #expect(SCNAntialiasingMode.none.sampleCount == 1)
        #expect(SCNAntialiasingMode.multisampling4X.sampleCount == 4)
        #expect(SCNAntialiasingMode.multisampling16X.sampleCount == 16)
    }
}

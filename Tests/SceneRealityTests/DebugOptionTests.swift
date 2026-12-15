import Foundation
import SceneCore
import Testing
@testable import SceneReality
@testable import SceneRealityPhysics

/// What a view draws to look into a scene.
@MainActor
@Suite("Debug options")
struct DebugOptionTests {

    private func draws(_ options: ARView.DebugOptions, _ entities: [Entity], at place: SIMD3<Float> = .zero) throws -> [DrawCall] {
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), backend: backend)
        let anchor = AnchorEntity(world: place)
        for entity in entities { anchor.addChild(entity) }
        view.scene.addAnchor(anchor)
        view.debugOptions = options
        _ = try view.renderFrame(atTime: 0)
        return try #require(backend.lastFrame).commands.compactMap { if case .draw(let call) = $0 { call } else { nil } }
    }

    @Test("Collision shapes are drawn as edges where their entities are, by how they move")
    func physics() throws {
        let ball = Entity(), wall = Entity(), gate = Entity()
        ball.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.1), .generateBox(size: [1, 2, 3]).offsetBy(translation: [0, 1, 0])]))
        ball.components.set(PhysicsBodyComponent(massProperties: .default, mode: .dynamic))
        ball.position = [1, 2, 3]
        wall.components.set(CollisionComponent(shapes: [.generateBox(size: [1, 1, 1])]))
        wall.components.set(PhysicsBodyComponent(massProperties: .default, mode: .static))
        gate.components.set(CollisionComponent(shapes: [.generateBox(size: [1, 1, 1])], mode: .trigger))
        #expect(try draws([], [ball, wall, gate]).isEmpty)
        let calls = try draws(.showPhysics, [ball, wall, gate])
        #expect(calls.count == 4 && calls.allSatisfy { $0.material.isWireframe && $0.material.lightingModel == .unlit && !$0.castsShadow })
        #expect(calls.map { $0.material.diffuse.color } == [SIMD4(0, 1, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(0.5, 0.5, 0.5, 1), SIMD4(0, 0.4, 1, 1)])
        #expect((calls[0].worldTransform.translation - SIMD3(1, 2, 3)).length < 0.05)
        let box = calls[1].mesh.bounds
        #expect((box.center - SIMD3(0, 1, 0)).length < 1e-5 && (box.extents - SIMD3(1, 2, 3)).length < 1e-5)
    }

    @Test("The world's axes and its anchors' are drawn in red, green and blue")
    func axes() throws {
        let world = try draws(.showWorldOrigin, [], at: [1, 0, 0])
        #expect(world.map { $0.material.diffuse.color } == [SIMD4(1, 0, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(0, 0, 1, 1)])
        #expect((world[0].worldTransform.translation - SIMD3(0.5, 0, 0)).length < 1e-5)
        let anchor = try draws(.showAnchorOrigins, [], at: [1, 0, 0])
        #expect(anchor.count == 3 && (anchor[1].worldTransform.translation - SIMD3(1, 0.05, 0)).length < 1e-5)
    }
}

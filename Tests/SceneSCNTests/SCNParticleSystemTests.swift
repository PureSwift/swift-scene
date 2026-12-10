import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneGraph

/// SceneKit particle systems, as Patchwork Dispatch's water sets them up.
@Suite struct SCNParticleSystemTests {

    private func controller(_ values: [Double], times: [Double]) -> SCNParticlePropertyController {
        let animation = CAKeyframeAnimation()
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: $0) }
        return SCNParticlePropertyController(animation: animation)
    }

    @Test func settingsReachTheSceneGraphSystem() {
        let system = SCNParticleSystem()
        system.birthRate = 14
        system.particleLifeSpan = 0.55
        system.particleLifeSpanVariation = 0.15
        system.particleSize = 0.016
        system.emittingDirection = SCNVector3(0, -0.4, 0.8)
        system.spreadingAngle = 25
        system.particleVelocity = 0.55
        system.acceleration = SCNVector3(0, -2.4, 0)
        system.stretchFactor = 0.05
        system.particleColor = SIMD4<Float>(1, 1, 1, 0.7)
        system.birthLocation = .volume
        system.orientationMode = .billboardYAligned
        system.sortingMode = .distance
        system.blendMode = .alpha
        let core = system.sceneGraphParticleSystem
        #expect(core.birthRate == 14)
        #expect(abs(core.lifeSpan - 0.55) < 1e-6 && abs(core.lifeSpanVariation - 0.15) < 1e-6)
        #expect(abs(core.size - 0.016) < 1e-6 && core.spreadingAngle == 25)
        #expect(core.emittingDirection == SIMD3(0, -0.4, 0.8))
        #expect(core.acceleration == SIMD3(0, -2.4, 0))
        #expect(core.color == SIMD4(1, 1, 1, 0.7))
        #expect(core.birthLocation == .volume && core.orientation == .billboardYAligned && core.sortingMode == .distance)
        #expect(core.blendMode == .alpha)
        #expect(system.blendMode == .alpha && system.birthLocation == .volume)
    }

    @Test func defaultsAreSceneKits() {
        let system = SCNParticleSystem()
        #expect(system.blendMode == .additive && system.sceneGraphParticleSystem.blendMode == .add)
        #expect(system.birthRate == 1 && system.particleLifeSpan == 1 && system.particleSize == 1)
        #expect(system.loops && system.emissionDuration == 1)
        #expect(system.orientationMode == .billboardScreenAligned && system.sortingMode == .none)
    }

    @Test func emitterShapeIsTheGeometrysMesh() {
        let system = SCNParticleSystem()
        system.emitterShape = SCNBox(width: 2, height: 0.001, length: 3, chamferRadius: 0)
        let bounds = system.sceneGraphParticleSystem.emitterShape?.bounds
        #expect(bounds.map { abs($0.max.x - 1) < 1e-5 && abs($0.max.z - 1.5) < 1e-5 } == true)
        system.emitterShape = nil
        #expect(system.sceneGraphParticleSystem.emitterShape == nil)
    }

    @Test func keyframeControllersBecomeCurves() throws {
        let system = SCNParticleSystem()
        system.propertyControllers = [
            .opacity: controller([0, 1, 1, 0], times: [0, 0.3, 0.55, 1]),
            .size: controller([0.3, 1, 0.3], times: [0, 0.5, 1]),
            .velocity: controller([1, 2], times: [0, 1]),
        ]
        let curves = system.sceneGraphParticleSystem.curves
        #expect(curves.count == 2)
        let opacity = try #require(curves[.opacity])
        #expect(opacity.keyTimes == [0, 0.3, 0.55, 1])
        #expect(abs(opacity.value(at: 0.15).x - 0.5) < 1e-5)
        let size = try #require(curves[.size])
        #expect(abs(size.value(at: 0.75).x - 0.65) < 1e-5)
    }

    @Test func basicAnimationsAndColoursMakeCurvesToo() throws {
        let fade = CABasicAnimation()
        fade.fromValue = 1.0
        fade.toValue = 0.0
        let tint = CAKeyframeAnimation()
        tint.values = [SIMD4<Float>(1, 0, 0, 1), SIMD4<Float>(0, 0, 1, 1)]
        let system = SCNParticleSystem()
        system.propertyControllers = [
            .opacity: SCNParticlePropertyController(animation: fade),
            .color: SCNParticlePropertyController(animation: tint),
        ]
        let curves = system.sceneGraphParticleSystem.curves
        #expect(try #require(curves[.opacity]).value(at: 0.25).x == 0.75)
        // sRGB in, linear out, evenly spaced without key times.
        #expect(try #require(curves[.color]).value(at: 1) == SIMD4(0, 0, 1, 1))
    }

    @Test func nodesEmitWhatIsAddedToThem() {
        let scene = SCNScene()
        let node = SCNNode()
        let system = SCNParticleSystem()
        system.birthRate = 20
        system.sceneGraphParticleSystem.randomSeed = 7
        #expect(node.particleSystems == nil)
        node.addParticleSystem(system)
        #expect(node.particleSystems?.first === system)
        scene.rootNode.addChildNode(node)
        scene.sceneGraphScene.update(by: .milliseconds(500))
        #expect((9...10).contains(node.sceneGraphNode.particles(of: system.sceneGraphParticleSystem).count))
        // A clone emits the same system, with particles of its own.
        let copy = node.clone()
        #expect(copy.particleSystems?.first === system)
        #expect(copy.sceneGraphNode.particles(of: system.sceneGraphParticleSystem).isEmpty)
        node.removeParticleSystem(system)
        #expect(node.particleSystems == nil)
        #expect(node.sceneGraphNode.particleSystems.isEmpty)
    }

    @Test func scenesEmitFromAPlace() {
        let scene = SCNScene()
        let system = SCNParticleSystem()
        system.birthRate = 20
        scene.addParticleSystem(system, transform: SCNMatrix4MakeTranslation(3, 0, 0))
        #expect(scene.particleSystems?.first === system)
        scene.sceneGraphScene.update(by: .milliseconds(500))
        var positions: [SIMD3<Float>] = []
        scene.sceneGraphScene.rootNode.enumerateHierarchy { node, _ in
            positions += node.particles(of: system.sceneGraphParticleSystem).map(\.position)
        }
        #expect(!positions.isEmpty && positions.allSatisfy { $0 == SIMD3(3, 0, 0) })
        // Not in the SceneKit tree.
        #expect(scene.rootNode.childNodes.isEmpty)
        scene.removeAllParticleSystems()
        #expect(scene.particleSystems == nil)
    }

    @Test func lightingReachesTheSceneGraphSystemAndCopies() {
        let system = SCNParticleSystem()
        #expect(!system.isLightingEnabled && !system.sceneGraphParticleSystem.isLightingEnabled)
        system.isLightingEnabled = true
        #expect(system.sceneGraphParticleSystem.isLightingEnabled)
        let copy = system.copy() as! SCNParticleSystem
        #expect(copy.isLightingEnabled && copy.sceneGraphParticleSystem.isLightingEnabled)
    }

    @Test func copiesKeepSettingsButEmitApart() {
        let system = SCNParticleSystem()
        system.birthRate = 14
        system.particleColor = SIMD4<Float>(1, 0, 0, 1)
        system.blendMode = .alpha
        system.propertyControllers = [.opacity: controller([1, 0], times: [0, 1])]
        let copy = system.copy() as! SCNParticleSystem
        #expect(copy !== system && copy.sceneGraphParticleSystem !== system.sceneGraphParticleSystem)
        #expect(copy.birthRate == 14 && copy.blendMode == .alpha)
        #expect(copy.sceneGraphParticleSystem.color == system.sceneGraphParticleSystem.color)
        #expect(copy.sceneGraphParticleSystem.curves == system.sceneGraphParticleSystem.curves)
    }
}

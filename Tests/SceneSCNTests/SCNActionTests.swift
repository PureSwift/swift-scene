import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool {
    (a - b).length <= tolerance
}

/// A scene holding `node`, which moves on as `step` says.
private func scene(with node: SCNNode) -> SCNScene {
    let scene = SCNScene()
    scene.rootNode.addChildNode(node)
    return scene
}

private extension SCNScene {

    func step(_ seconds: Double) {
        sceneGraphScene.update(by: .seconds(seconds))
    }
}

@Suite struct SCNActionTests {

    @Test func movesOverItsDurationAndCompletes() {
        let node = SCNNode()
        let scene = scene(with: node)
        var completed = 0
        node.runAction(.move(by: SCNVector3(2, 0, 0), duration: 1), forKey: "move") { completed += 1 }
        #expect(node.hasActions)
        #expect(node.actionKeys == ["move"])
        #expect(node.action(forKey: "move") != nil)

        scene.step(0.5)
        #expect(close(node.simdPosition, SIMD3(1, 0, 0)))
        scene.step(0.75)
        #expect(close(node.simdPosition, SIMD3(2, 0, 0)))
        #expect(completed == 1)
        #expect(!node.hasActions)
        #expect(node.action(forKey: "move") == nil)
    }

    @Test func sequencesRepeatsAndDurations() {
        let step = SCNAction.moveBy(x: 1, y: 0, z: 0, duration: 0.5)
        let sequence = SCNAction.sequence([step, .wait(duration: 0.5), step])
        #expect(sequence.duration == 1.5)
        #expect(SCNAction.group([step, .wait(duration: 2)]).duration == 2)
        #expect(SCNAction.repeat(step, count: 3).duration == 1.5)
        #expect(SCNAction.repeatForever(step).duration == .infinity)

        let node = SCNNode()
        let scene = scene(with: node)
        node.runAction(.repeat(sequence, count: 2))
        scene.step(1)
        #expect(close(node.simdPosition, SIMD3(1, 0, 0)))
        scene.step(2)
        #expect(close(node.simdPosition, SIMD3(4, 0, 0)))
        #expect(!node.hasActions)
    }

    @Test func reversedRunsBack() {
        let node = SCNNode()
        let scene = scene(with: node)
        let move = SCNAction.move(by: SCNVector3(0, 3, 0), duration: 1)
        node.runAction(.sequence([move, move.reversed()]))
        scene.step(1)
        #expect(close(node.simdPosition, SIMD3(0, 3, 0)))
        scene.step(1)
        #expect(close(node.simdPosition, .zero))
    }

    @Test func speedAndTiming() {
        let node = SCNNode()
        let scene = scene(with: node)
        let fast = SCNAction.move(to: SCNVector3(4, 0, 0), duration: 1)
        fast.speed = 2
        node.runAction(fast)
        scene.step(0.25)
        #expect(close(node.simdPosition, SIMD3(2, 0, 0)))

        let eased = SCNNode()
        scene.rootNode.addChildNode(eased)
        let easeIn = SCNAction.move(to: SCNVector3(1, 0, 0), duration: 1)
        easeIn.timingMode = .easeIn
        eased.runAction(easeIn)
        scene.step(0.5)
        // Easing in, half the time covers a quarter of the way.
        #expect(close(eased.simdPosition, SIMD3(0.25, 0, 0)))
    }

    @Test func blocksGetTheSceneKitNode() {
        let node = SCNNode()
        node.name = "runner"
        let scene = scene(with: node)
        var seen: [String?] = []
        var lastElapsed: CGFloat = -1
        node.runAction(.sequence([
            .run { seen.append($0.name) },
            .customAction(duration: 1) { node, elapsed in
                seen.append(node.name)
                lastElapsed = elapsed
            },
        ]))
        scene.step(0.5)
        scene.step(0.5)
        #expect(seen.allSatisfy { $0 == "runner" })
        #expect(seen.count >= 3)
        #expect(abs(lastElapsed - 1) < 1e-6)
    }

    @Test func removingFromParentKeepsTheTreesInStep() {
        let node = SCNNode()
        let scene = scene(with: node)
        node.runAction(.sequence([.wait(duration: 0.5), .removeFromParentNode()]))
        scene.step(0.6)
        #expect(scene.rootNode.childNodes.isEmpty)
        #expect(node.parent == nil)
        #expect(scene.sceneGraphScene.rootNode.children.allSatisfy { $0 !== node.sceneGraphNode })
    }

    @Test func fadesHidesAndTurns() {
        let node = SCNNode()
        let scene = scene(with: node)
        node.runAction(.group([
            .fadeOut(duration: 1),
            .rotate(by: .pi / 2, around: SCNVector3(0, 1, 0), duration: 1),
            .scale(to: 2, duration: 1),
        ]))
        scene.step(1)
        #expect(abs(node.opacity) < 1e-5)
        #expect(close(node.simdScale, SIMD3(repeating: 2)))
        #expect(close(node.simdWorldFront, SIMD3(-1, 0, 0)))

        node.runAction(.hide())
        scene.step(0.1)
        #expect(node.isHidden)
        node.runAction(.hide().reversed())
        scene.step(0.1)
        #expect(!node.isHidden)
    }

    @Test func aKeyReplacesAndRemoves() {
        let node = SCNNode()
        let scene = scene(with: node)
        node.runAction(.move(by: SCNVector3(10, 0, 0), duration: 1), forKey: "go")
        node.runAction(.move(by: SCNVector3(0, 10, 0), duration: 1), forKey: "go")
        scene.step(1)
        #expect(close(node.simdPosition, SIMD3(0, 10, 0)))

        node.runAction(.repeatForever(.moveBy(x: 1, y: 0, z: 0, duration: 1)), forKey: "spin")
        node.removeAction(forKey: "spin")
        #expect(!node.hasActions)
        node.runAction(.wait(duration: 5))
        node.removeAllActions()
        #expect(!node.hasActions)
    }

    @Test func pausedNodesWait() {
        let node = SCNNode()
        let scene = scene(with: node)
        node.runAction(.move(by: SCNVector3(1, 0, 0), duration: 1))
        node.isPaused = true
        scene.step(1)
        #expect(close(node.simdPosition, .zero))
        node.isPaused = false
        scene.step(1)
        #expect(close(node.simdPosition, SIMD3(1, 0, 0)))
    }
}

@Suite struct SCNTransactionTests {

    @Test func changesOutsideATransactionAreImmediate() {
        let node = SCNNode()
        node.simdPosition = SIMD3(1, 2, 3)
        #expect(close(node.sceneGraphNode.position, SIMD3(1, 2, 3)))
    }

    @Test func animatesNodePropertiesAndCompletes() {
        let node = SCNNode()
        let scene = scene(with: node)
        var completed = 0
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        SCNTransaction.completionBlock = { completed += 1 }
        node.simdPosition = SIMD3(4, 0, 0)
        node.opacity = 0
        node.simdEulerAngles = SIMD3(0, .pi / 2, 0)
        SCNTransaction.commit()

        // What was set reads back at once; the drawn node hasn't moved yet.
        #expect(close(node.simdPosition, SIMD3(4, 0, 0)))
        #expect(node.opacity == 0)
        #expect(close(node.simdEulerAngles, SIMD3(0, .pi / 2, 0)))
        #expect(close(node.sceneGraphNode.position, .zero))
        #expect(completed == 0)

        scene.step(0.5)
        #expect(close(node.sceneGraphNode.position, SIMD3(2, 0, 0)))
        #expect(abs(node.sceneGraphNode.opacity - 0.5) < 1e-5)
        #expect(completed == 0)

        scene.step(0.6)
        #expect(close(node.sceneGraphNode.position, SIMD3(4, 0, 0)))
        #expect(node.sceneGraphNode.opacity == 0)
        #expect(close(node.sceneGraphNode.eulerAngles, SIMD3(0, .pi / 2, 0)))
        #expect(completed == 1)
        scene.step(1)
        #expect(completed == 1)
    }

    @Test func readsBackWhatWasSetForRelativeChanges() {
        let node = SCNNode()
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        node.simdPosition.x += 1
        node.simdPosition.x += 1
        SCNTransaction.commit()
        #expect(close(node.simdPosition, SIMD3(2, 0, 0)))
    }

    @Test func disabledOrZeroDurationIsImmediate() {
        let node = SCNNode()
        var completed = false
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        SCNTransaction.completionBlock = { completed = true }
        node.simdScale = SIMD3(repeating: 3)
        SCNTransaction.commit()
        #expect(close(node.sceneGraphNode.scale, SIMD3(repeating: 3)))
        #expect(completed)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        node.simdPosition = SIMD3(0, 1, 0)
        SCNTransaction.commit()
        #expect(close(node.sceneGraphNode.position, SIMD3(0, 1, 0)))
    }

    @Test func anOuterTransactionWaitsForItsInnerAnimations() {
        let node = SCNNode()
        let scene = scene(with: node)
        var finished: [String] = []
        SCNTransaction.begin()
        SCNTransaction.completionBlock = { finished.append("outer") }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 2
        SCNTransaction.completionBlock = { finished.append("inner") }
        node.simdPosition = SIMD3(2, 0, 0)
        SCNTransaction.commit()
        SCNTransaction.commit()
        scene.step(1)
        #expect(finished.isEmpty)
        scene.step(1.1)
        #expect(finished == ["inner", "outer"])
    }

    @Test func aMatrixSetEndsTheAnimation() {
        let node = SCNNode()
        let scene = scene(with: node)
        var completed = false
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        SCNTransaction.completionBlock = { completed = true }
        node.simdPosition = SIMD3(5, 0, 0)
        SCNTransaction.commit()
        scene.step(0.5)
        node.simdTransform = matrix_identity_float4x4
        #expect(completed)
        #expect(close(node.simdPosition, .zero))
        scene.step(1)
        #expect(close(node.sceneGraphNode.position, .zero))
    }

    @Test func valuesAndDefaults() {
        SCNTransaction.begin()
        #expect(SCNTransaction.animationDuration == 0.25)
        SCNTransaction.setValue(7, forKey: "mine")
        #expect(SCNTransaction.value(forKey: "mine") as? Int == 7)
        SCNTransaction.commit()
        #expect(SCNTransaction.value(forKey: "mine") == nil)
        #expect(SCNTransaction.animationDuration == 0)
    }
}

@Suite struct SCNConstraintTests {

    @Test func lookAtTurnsToTheTarget() {
        let scene = SCNScene()
        let target = SCNNode(), watcher = SCNNode()
        target.simdPosition = SIMD3(10, 0, 0)
        scene.rootNode.addChildNode(target)
        scene.rootNode.addChildNode(watcher)
        let lookAt = SCNLookAtConstraint(target: target)
        watcher.constraints = [lookAt]
        #expect(watcher.constraints?.first === lookAt)
        scene.step(1 / 60)
        #expect(close(watcher.simdWorldFront, SIMD3(1, 0, 0)))

        // Following the target as it moves, and letting go once disabled.
        target.simdPosition = SIMD3(0, 0, 10)
        scene.step(1 / 60)
        #expect(close(watcher.simdWorldFront, SIMD3(0, 0, 1)))
        lookAt.isEnabled = false
        target.simdPosition = SIMD3(-10, 0, 0)
        scene.step(1 / 60)
        #expect(close(watcher.simdWorldFront, SIMD3(0, 0, 1)))
    }

    @Test func distanceKeepsWithinRange() {
        let scene = SCNScene()
        let target = SCNNode(), follower = SCNNode()
        follower.simdPosition = SIMD3(10, 0, 0)
        scene.rootNode.addChildNode(target)
        scene.rootNode.addChildNode(follower)
        let distance = SCNDistanceConstraint(target: target)
        #expect(distance.maximumDistance == .infinity)
        distance.maximumDistance = 4
        follower.constraints = [distance]
        scene.step(1 / 60)
        #expect(close(follower.simdWorldPosition, SIMD3(4, 0, 0)))
    }

    @Test func billboardFacesTheCamera() {
        let scene = SCNScene()
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.simdPosition = SIMD3(0, 0, 5)
        let sign = SCNNode()
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(sign)
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .Y
        #expect(billboard.freeAxes == .Y)
        sign.constraints = [billboard]
        camera.simdPosition = SIMD3(5, 3, 0)
        scene.step(1 / 60)
        // +z toward the camera, turning only about y.
        let back = sign.simdConvertVector(SIMD3(0, 0, 1), to: nil)
        #expect(close(back, SIMD3(1, 0, 0)))
    }

    @Test func transformBlocksGetTheSceneKitNode() {
        let scene = SCNScene()
        let a = SCNNode(), b = SCNNode()
        a.name = "a"
        b.name = "b"
        scene.rootNode.addChildNode(a)
        scene.rootNode.addChildNode(b)
        var seen: Set<String> = []
        let floor = SCNTransformConstraint.positionConstraint(inWorldSpace: true) { node, position in
            seen.insert(node.name ?? "")
            var position = position
            position.y = max(position.y, 0)
            return position
        }
        a.constraints = [floor]
        b.constraints = [floor]
        a.simdPosition = SIMD3(1, -5, 0)
        b.simdPosition = SIMD3(2, -1, 0)
        scene.step(1 / 60)
        #expect(seen == ["a", "b"])
        #expect(close(a.simdWorldPosition, SIMD3(1, 0, 0)))
        #expect(close(b.simdWorldPosition, SIMD3(2, 0, 0)))

        // Half the influence goes half the way.
        floor.influenceFactor = 0.5
        a.simdPosition = SIMD3(1, -4, 0)
        scene.step(1 / 60)
        #expect(close(a.simdWorldPosition, SIMD3(1, -2, 0)))
    }

    @Test func constraintsApplyAfterActions() {
        let scene = SCNScene()
        let target = SCNNode(), watcher = SCNNode()
        target.simdPosition = SIMD3(10, 0, 0)
        scene.rootNode.addChildNode(target)
        scene.rootNode.addChildNode(watcher)
        watcher.constraints = [SCNLookAtConstraint(target: target)]
        // An action turning the node away is overruled each update.
        watcher.runAction(.repeatForever(.rotate(by: 1, around: SCNVector3(0, 1, 0), duration: 0.1)))
        scene.step(0.05)
        #expect(close(watcher.simdWorldFront, SIMD3(1, 0, 0)))
    }
}

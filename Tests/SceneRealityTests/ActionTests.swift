import Foundation
import SceneCore
@testable import SceneReality
@testable import SceneRealityPhysics
import Testing

/// Entity actions, blend trees, and animations of joints, blend shapes and materials. The expected numbers are what
/// Apple's RealityKit (macOS 27) gave for the same entities.
@MainActor
@Suite struct ActionTests {

    let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
    let root = AnchorEntity(world: SIMD3<Float>(0, 0, 0))

    init() { view.scene.addAnchor(root) }

    func step(_ time: TimeInterval) { view.scene.update(deltaTime: time) }

    /// An update without time: the first shows an animation at its start, and one after its end ends it.
    func begin() { step(0) }

    func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 2e-3) -> Bool { (a - b).length < tolerance }

    func near(_ a: Quaternion, _ b: SIMD4<Float>, _ tolerance: Float = 2e-3) -> Bool {
        1 - abs((a.vector * b).sum() / (b * b).sum().squareRoot()) < tolerance * tolerance
    }

    /// Scaled by two, turned a quarter about z and a metre along x.
    static let base = Transform(scale: SIMD3(2, 2, 2), rotation: Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1)),
                                translation: SIMD3(1, 0, 0))

    /// Where an action has an entity after a tenth of a second and after a second.
    func done<A: EntityAction>(_ action: A, from base: Transform = ActionTests.base, under parent: Entity? = nil,
                               size: Float = 1, bind: BindTarget? = .transform) throws -> (soon: Transform, end: Transform) {
        let entity = ModelEntity(mesh: .generateBox(size: size))
        entity.transform = base
        (parent ?? root).addChild(entity)
        entity.playAnimation(try .makeActionAnimation(for: action, duration: 1, bindTarget: bind))
        begin()
        step(0.1)
        let soon = entity.transform
        step(1)
        return (soon, entity.transform)
    }

    // MARK: Built-in actions

    @Test func spinsAndOrbits() throws {
        let spin = try done(SpinAction(revolutions: 0.25, timingFunction: .linear))
        #expect(near(spin.soon.rotation, SIMD4(-0.055, 0.055, 0.705, 0.705)))
        #expect(near(spin.end.rotation, SIMD4(-0.5, 0.5, 0.5, 0.5)))
        #expect(spin.end.translation == SIMD3(1, 0, 0) && near(spin.end.scale, SIMD3(2, 2, 2)))
        // Without a target nothing's animated.
        #expect(try done(SpinAction(revolutions: 0.25), bind: nil).end == ActionTests.base)

        let pivot = Entity()
        pivot.name = "pivot"
        pivot.transform = Transform(scale: .one, rotation: Quaternion(angle: .pi / 2, around: SIMD3(1, 0, 0)), translation: SIMD3(0, 1, 0))
        root.addChild(pivot)
        let orbit = try done(OrbitEntityAction(pivotEntity: .entityNamed("pivot"), revolutions: 0.25))
        #expect(near(orbit.soon.translation, SIMD3(0.988, 0.012, -0.221)))
        #expect(near(orbit.end.translation, SIMD3(0, 1, -1.414)))
        #expect(near(orbit.end.rotation, SIMD4(0, 0, 0.707, 0.707)))
        let path = try done(OrbitEntityAction(pivotEntity: .entityNamed("pivot"), revolutions: 0.25, isOrientedToPath: true))
        #expect(near(path.soon.rotation, SIMD4(0.078, 0, 0.705, 0.705)))
        #expect(near(path.end.rotation, SIMD4(0.707, 0, 0.5, 0.5)))
    }

    @Test func goesFromAndToInEachSpace() throws {
        let parent = Entity(), pivot = Entity()
        parent.position = SIMD3(0, 0, 5)
        pivot.name = "pivot"
        pivot.transform = Transform(scale: .one, rotation: Quaternion(angle: .pi / 2, around: SIMD3(1, 0, 0)), translation: SIMD3(0, 1, 0))
        root.addChild(parent)
        root.addChild(pivot)
        let to = Transform(scale: .one, rotation: .identity, translation: SIMD3(0, 0, 3))
        typealias Move = FromToByAction<Transform>
        func end(_ action: Move) throws -> SIMD3<Float> { try done(action, under: parent).end.translation }
        #expect(near(try end(Move(to: to, mode: .parent)), SIMD3(0, 0, 3)))
        #expect(near(try end(Move(to: to, mode: .local)), SIMD3(1, 0, 6)))
        #expect(near(try end(Move(to: to, mode: .scene)), SIMD3(0, 0, -2)))
        #expect(near(try end(Move(to: to)), SIMD3(0, 0, -2)))
        #expect(near(try end(Move(to: to, mode: .relative(to: .entityNamed("pivot")))), SIMD3(0, -2, -5)))
        #expect(near(try end(Move(by: to)), SIMD3(1, 0, 6)))
        #expect(near(try end(Move(from: to, by: to)), SIMD3(0, 0, 1)))
        #expect(near(try done(Move(from: to, by: to), under: parent).soon.translation, SIMD3(0, 0, -1.7)))
        let opacity = ModelEntity()
        root.addChild(opacity)
        opacity.playAnimation(try .makeActionAnimation(for: FromToByAction<Float>(to: 0.5), duration: 1, bindTarget: .opacity))
        begin()
        step(0.5)
        #expect(abs((opacity.components[OpacityComponent.self]?.opacity ?? 0) - 0.75) < 1e-4)
    }

    @Test func emphasizesAsLargeAsTheEntity() throws {
        let flip = EmphasizeAction(motionType: .flip)
        let small = try done(flip, from: .identity), large = try done(flip, from: .identity, size: 2)
        #expect(abs(large.soon.translation.y - 2 * small.soon.translation.y) < 1e-3 && small.soon.translation.y > 0.8)
        // Up is the entity's own: turned a quarter, along -x, and twice as far for twice the scale.
        let turned = try done(flip)
        #expect(abs((turned.soon.translation.x - 1) + 2 * small.soon.translation.y) < 1e-3)
        for motion in [EmphasizeAction.EmphasisMotionType.blink, .bounce, .flip, .float, .jiggle, .pop, .pulse, .spin] {
            for style in [EmphasizeAction.EmphasisAnimationStyle.basic, .playful, .wild] {
                let action = EmphasizeAction(motionType: motion, style: style)
                for time in [Float(0), 1] {
                    let place = action.motion(at: time)
                    #expect(near(place.translation, .zero, 1e-4) && near(place.scale, .one, 1e-4), "\(motion) \(style) \(time)")
                    #expect(near(place.rotation, SIMD4(0, 0, 0, 1), 1e-3), "\(motion) \(style) \(time)")
                }
                #expect((1..<20).contains { action.motion(at: Float($0) / 20) != .identity })
            }
        }
    }

    @Test func actsOnOtherEntities() throws {
        let other = ModelEntity(mesh: .generateBox(size: 1))
        other.name = "other"
        root.addChild(other)
        other.components.set(AnimationLibraryComponent(animations: [
            "go": try .generate(with: FromToByAnimation<Transform>(to: Transform(scale: .one, rotation: .identity, translation: SIMD3(4, 0, 0)),
                                                                   duration: 1, bindTarget: .transform)),
        ]))
        let entity = Entity()
        root.addChild(entity)
        let play = PlayAnimationAction(animationName: "go", targetEntity: .entityNamed("other"), useParentedControllers: true)
        let controller = entity.playAnimation(try .makeActionAnimation(for: play, duration: 2))
        begin(); begin(); step(0.25); step(0.25)
        let reached = other.position.x
        #expect(reached > 0.9)
        controller.pause()
        begin(); begin()
        step(0.25)
        #expect(other.position.x == reached)
        controller.stop()
        entity.playAnimation(try .makeActionAnimation(for: SetEntityEnabledAction(targetEntity: .entityNamed("other"), isEnabled: false)))
        step(0.1)
        #expect(!other.isEnabled)

        let box = ShapeResource.generateBox(size: .one)
        let body = ModelEntity(mesh: .generateBox(size: 1), materials: [], collisionShape: box, mass: 2)
        root.addChild(body)
        step(1.0 / 60)
        body.components.set(PhysicsMotionComponent())
        body.playAnimation(try .makeActionAnimation(for: ImpulseAction(linearImpulse: SIMD3(4, 0, 0))))
        step(1.0 / 60); step(1.0 / 60)
        #expect(abs((body.components[PhysicsMotionComponent.self]?.linearVelocity.x ?? 0) - 2) < 0.05)
    }

    @Test func facesTheCameraForAWhile() throws {
        let entity = Entity()
        root.addChild(entity)
        let action = BillboardAction(transitionIn: .init(duration: 0.5, timingFunction: .linear))
        entity.playAnimation(try .makeActionAnimation(for: action, duration: 1))
        begin()
        step(0.25)
        #expect(abs((entity.components[BillboardComponent.self]?.blendFactor ?? 0) - 0.5) < 1e-4)
        step(0.5)
        #expect(entity.components[BillboardComponent.self]?.blendFactor == 1)
        step(0.5)
        #expect(entity.components[BillboardComponent.self] == nil)
    }

    // MARK: Own actions

    struct Note: EntityAction {
        typealias EventParameterType = String
        var animatedValueType: (any AnimatableData.Type)? { Float.self }
    }

    @Test func tellsOfItsTimes() throws {
        Note.unsubscribeAll()
        defer { Note.unsubscribeAll() }
        var heard: [String] = []
        let names: [(ActionEventType, String)] = [(.started, "started"), (.updated, "updated"), (.ended, "ended"), (.skipped, "skipped"),
                                                  (.paused, "paused"), (.resumed, "resumed"), (.terminated, "terminated")]
        for (type, name) in names {
            Note.subscribe(to: type) { event in
                heard.append(name + (event.parameter.map { " " + $0 } ?? ""))
                if name == "started" || name == "updated" { event.animationState?.storeAnimatedValue(Float(0.25)) }
                #expect(event.playbackController.entity === event.targetEntity)
            }
        }
        let entity = ModelEntity(mesh: .generateBox(size: 1))
        root.addChild(entity)
        let animation = try AnimationResource.generate(with: ActionAnimation(
            for: Note(), events: [.init(startTime: 0, duration: 0.5, parameter: "x"), .init(startTime: 0.5, duration: 0.25, parameter: "y")],
            bindTarget: .opacity))
        #expect(animation.definition.duration == 0.75)
        var controller = entity.playAnimation(animation)
        #expect(heard.isEmpty)
        begin()
        #expect(heard == ["started x", "updated x"])
        #expect(entity.components[OpacityComponent.self]?.opacity == 0.25)
        step(0.25)
        controller.pause(); controller.resume()
        step(0.3); step(0.3); begin()
        #expect(heard == ["started x", "updated x", "updated x", "paused x", "resumed x", "ended x", "started y", "updated y", "ended y", "terminated"])

        heard = []
        controller = entity.playAnimation(animation)
        begin()
        controller.time = 0.6
        begin()
        #expect(heard == ["started x", "updated x", "ended x", "started y", "updated y"])
        controller.stop()
        begin()
        #expect(heard.last == "terminated")

        // Jumping over the whole of one skips it.
        heard = []
        let late = try AnimationResource.generate(with: ActionAnimation(
            for: Note(), events: [.init(startTime: 0.2, duration: 0.2, parameter: "z"), .init(startTime: 0.8, duration: 0.2)], bindTarget: .opacity))
        controller = entity.playAnimation(late)
        begin()
        controller.time = 0.6
        begin()
        #expect(heard == ["skipped z"])
        controller.stop()
    }

    final class Log { var lines: [String] = [] }

    struct Counter: ActionHandlerProtocol {
        typealias ActionType = Count
        let log: Log
        var updates = 0
        mutating func actionStarted(event: EventType) { log.lines.append("start") }
        mutating func actionUpdated(event: EventType) { updates += 1 }
        mutating func actionEnded(event: EventType) { log.lines.append("end \(updates)") }
    }

    struct Count: EntityAction {
        var animatedValueType: (any AnimatableData.Type)? { nil }
    }

    @Test func handlersKeepState() throws {
        let log = Log()
        Counter.register { _ in Counter(log: log) }
        let entity = Entity()
        root.addChild(entity)
        entity.playAnimation(try .makeActionAnimation(for: Count(), duration: 1, repeatMode: .repeat, trimDuration: 2))
        for _ in 0..<9 { step(0.25) }
        #expect(log.lines == ["start", "end 4", "start", "end 4"])
    }

    @Test func actionsAreCoded() throws {
        func back<T: Codable>(_ value: T) throws -> T { try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value)) }
        let move = try back(FromToByAction<Transform>(to: ActionTests.base, mode: .relative(to: .entityPath(BindTarget.entity("a").entity("b"))),
                                                      timing: .easeIn))
        #expect(move.to == ActionTests.base && move.from == nil && move.timingFunction == .easeIn)
        #expect(move.mode == .relative(to: .entityPath(BindTarget.entity("a").entity("b"))))
        #expect(try back(PlayAnimationAction(animationName: "x", handoffType: .replace())).handoffType == .replace())
        #expect(try back(EmphasizeAction(motionType: .pop, style: .wild)).style == .wild)
        #expect(try back(OrbitEntityAction(pivotEntity: .sourceEntity, revolutions: 2)).pivotEntity == .sourceEntity)
        #expect(throws: (any Error).self) { try back(FromToByAction<Unread>(to: Unread())) }
    }

    struct Unread: AnimatableData {}

    // MARK: Blend trees

    @Test func blendsByWeight() throws {
        func still(_ x: Float, _ duration: TimeInterval = 1) -> FromToByAnimation<Transform> {
            let place = Transform(scale: .one, rotation: .identity, translation: SIMD3(x, 0, 0))
            return .init(from: place, to: place, duration: duration, bindTarget: .transform)
        }
        func node(_ x: Float, _ weight: BlendWeight, _ duration: TimeInterval = 1) -> BlendTreeSourceNode {
            BlendTreeSourceNode(source: still(x, duration), weight: weight)
        }
        func result(_ nodes: [any BlendTreeNode], adds: Bool = false, treeAdds: Bool = false, at time: TimeInterval = 0.5) throws -> Float {
            let entity = Entity()
            entity.position.x = 10
            root.addChild(entity)
            entity.playAnimation(try .generate(with: BlendTreeAnimation<Transform>(
                blend(sources: nodes, isAdditive: adds), isAdditive: treeAdds, bindTarget: .transform)))
            begin()
            step(time)
            return entity.position.x
        }
        #expect(abs(try result([node(1, .value(0.5)), node(2, .value(0.25))]) - 4.0 / 3) < 1e-4)
        #expect(try result([node(1, .value(1)), node(2, .value(1))]) == 1.5)
        #expect(try result([node(1, .value(1)), node(2, .value(0.5))], adds: true) == 3)
        #expect(try result([node(1, .value(1)), node(2, .value(1))], treeAdds: true) == 11.5)
        #expect(abs(try result([node(1, .parameter("a", defaultWeight: 0.25)), node(2, .value(1))]) - 1.8) < 1e-4)
        #expect(try result([node(1, .value(0)), node(2, .value(0))]) == 10)
        // One that's over counts as what was there.
        #expect(try result([node(1, .value(1), 0.5), node(2, .value(1), 2)], at: 0.9) == 6)
        #expect(BlendTreeAnimation<Transform>(blend(node(1, .value(1), 0.5), node(2, .value(1), 2))).duration == 2)
    }

    // MARK: Libraries

    @Test func librariesKeepAnimationsByName() throws {
        let a = try AnimationResource.generate(with: FromToByAnimation<Transform>(
            to: Transform(scale: .one, rotation: .identity, translation: SIMD3(1, 0, 0)), bindTarget: .transform))
        var library = AnimationLibraryComponent(animations: ["a": a, "b": a], automaticallyPlaysDefaultAnimation: true)
        library.defaultKey = "a"
        #expect(library.animations.map(\.key) == ["a", "b"] && library.defaultAnimation === a)
        let entity = Entity()
        entity.components.set(library)
        root.addChild(entity)
        begin(); step(0.5); step(0.5)
        #expect(entity.position.x == 1)
        step(0.5)
        #expect(entity.position.x == 1)
        #expect(entity.playAnimation(named: "b").isValid)
        library.removeAll(resource: a)
        #expect(library.animations.isEmpty && library.defaultAnimation == nil)
    }

    // MARK: Joints, blend shapes and materials

    func arm() throws -> ModelEntity {
        let entity = ModelEntity(mesh: try MeshContentsTests.arm(), materials: [PhysicallyBasedMaterial()])
        root.addChild(entity)
        return entity
    }

    @Test func animatesJoints() throws {
        let entity = try arm()
        let raised = Transform(scale: SIMD3(3, 3, 3), rotation: .identity, translation: SIMD3(0, 5, 0))
        // Only "b", and only where it is.
        entity.playAnimation(try .generate(with: FromToByAnimation<JointTransforms>(
            jointNames: ["b"], isScaleAnimated: false, to: [raised], duration: 1, bindTarget: .jointTransforms)))
        begin()
        step(0.5)
        #expect(near(entity.jointTransforms[1].translation, SIMD3(0, 3, 0)) && entity.jointTransforms[1].scale == .one)
        #expect(entity.jointTransforms[0] == .identity)
        step(0.6)
        #expect(near(entity.jointTransforms[1].translation, SIMD3(0, 5, 0)))
        // Two at once, of different joints.
        let other = try arm()
        let aside = Transform(scale: .one, rotation: .identity, translation: SIMD3(1, 0, 0))
        other.playAnimation(try .generate(with: SampledAnimation<JointTransforms>(
            jointNames: ["a"], frames: [[aside], [aside]], frameInterval: 1, bindTarget: .skeletalPose("s"))))
        other.playAnimation(try .generate(with: SampledAnimation<JointTransforms>(
            jointNames: ["b", "missing"], frames: [[raised, aside]], frameInterval: 2, bindTarget: .jointTransforms)), handoffType: .compose)
        step(0.1)
        #expect(near(other.jointTransforms[0].translation, SIMD3(1, 0, 0)) && near(other.jointTransforms[1].translation, SIMD3(0, 5, 0)))
    }

    @Test func animatesBlendShapesAndMaterials() throws {
        let entity = try arm()
        entity.playAnimation(try .generate(with: FromToByAnimation<BlendShapeWeights>(
            weightNames: ["grow"], from: [0], to: [1], duration: 1, bindTarget: .blendShapeWeightsAtIndex())))
        entity.playAnimation(try .generate(with: FromToByAnimation<Float>(
            from: 0, to: 1, duration: 1, bindTarget: .material(0).roughnessScale)), handoffType: .compose)
        entity.playAnimation(try .generate(with: FromToByAnimation<SIMD3<Float>>(
            from: .zero, to: SIMD3(1, 0, 0), duration: 1, bindTarget: .material(0).baseColorTint)), handoffType: .compose)
        entity.playAnimation(try .generate(with: FromToByAnimation<SIMD2<Float>>(
            from: .zero, to: SIMD2(1, 0), duration: 1, bindTarget: .material(0).textureCoordinate.offset)), handoffType: .compose)
        begin()
        step(0.5)
        #expect(entity.blendWeights == [[0.5]])
        let material = try #require(entity.model?.materials.first as? PhysicallyBasedMaterial)
        #expect(material.roughness.scale == 0.5 && material.textureCoordinateTransform.offset == SIMD2(0.5, 0))
        #expect(abs(material.baseColor.tint.linearRGBA.x - 0.5) < 1e-3 && material.baseColor.tint.linearRGBA.y < 1e-3)
    }

    @Test func rootMotionMovesTheEntity() throws {
        let entity = try arm()
        entity.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        func joint(_ x: Float, _ y: Float) -> JointTransforms { [Transform(scale: .one, rotation: .identity, translation: SIMD3(x, y, 0))] }
        let walk = SampledAnimation<JointTransforms>(jointNames: ["a"], frames: [joint(0, 0), joint(1, 1), joint(2, 0)], frameInterval: 0.5,
                                                     bindTarget: .jointTransforms, repeatMode: .repeat, trimEnd: 1, trimDuration: .infinity)
        let moving = try walk.processAndCreateAnimation(operations: [.extractRootMotion(jointName: "a")])
        entity.playAnimation(try .generate(with: moving))
        begin()
        step(0.5)
        // It goes along its own x, which is the parent's -z; up and down stays the joint's.
        #expect(near(entity.position, SIMD3(0, 0, -1)), "\(entity.position)")
        #expect(near(entity.jointTransforms[0].translation, SIMD3(0, 1, 0)))
        step(0.5); step(0.5); step(0.5)
        #expect(near(entity.position, SIMD3(0, 0, -4)), "\(entity.position)")

        var moved = Transform.identity
        let hearing = view.scene.subscribe(to: AnimationEvents.RootMotionDidUpdate.self) { event in
            moved = event.rootMotionTransform
            event.suppressesAutomaticApplication = true
        }
        step(0.25)
        #expect(near(entity.position, SIMD3(0, 0, -4)) && near(moved.translation, SIMD3(0.5, 0, 0)))
        hearing.cancel()
    }

    @Test func convertsAnimations() throws {
        func place(_ x: Float) -> Transform { Transform(scale: .one, rotation: .identity, translation: SIMD3(x, 0, 0)) }
        let animation = SampledAnimation<JointTransforms>(jointNames: ["a", "b"], frames: [[place(1), place(2)], [place(3), place(5)]])
        let skeleton = try SkeletonResource(named: "s", rootJoint: .init("a", restPoseTransform: place(0.5)) {
            try .init("b", restPoseTransform: place(1))
        })
        let first = try #require(try animation.processAndCreateAnimation(operations: [.convertToAdditiveUsingFirstSample()]) as? SampledAnimation<JointTransforms>)
        #expect(first.isAdditive && first.frames[1].map(\.translation.x) == [2, 3])
        let rest = try #require(try animation.processAndCreateAnimation(for: skeleton, operations: [.convertToAdditiveUsingRestPose()], name: "n") as? SampledAnimation<JointTransforms>)
        #expect(rest.frames[0].map(\.translation.x) == [0.5, 1] && rest.name == "n")
        let without = try #require(try animation.processAndCreateAnimation(operations: [.removeAnimation(for: "a")]) as? SampledAnimation<JointTransforms>)
        #expect(without.jointNames == ["b"] && without.frames[1].map(\.translation.x) == [5])
        #expect(throws: (any Error).self) { try animation.processAndCreateAnimation(operations: [.convertToAdditiveUsingRestPose()]) }
    }

    // MARK: Retargeting

    /// Hips with two legs and two arms, named one way or another, its limbs a length.
    static func body(_ style: (String, String) -> String, limb: Float) throws -> SkeletonResource {
        typealias Joint = SkeletonResource.Joint
        func at(_ x: Float, _ y: Float) -> Transform { Transform(scale: .one, rotation: .identity, translation: SIMD3(x, y, 0)) }
        return try SkeletonResource(named: "body", rootJoint: Joint(style("", "Hips"), restPoseTransform: at(0, 2 * limb)) {
            try ["Left", "Right"].map { side in
                try Joint(style(side, "UpLeg"), restPoseTransform: at(side == "Left" ? 0.1 : -0.1, 0)) {
                    try Joint(style(side, "Leg"), restPoseTransform: at(0, -limb)) {
                        try Joint(style(side, "Foot"), restPoseTransform: at(0, -limb))
                    }
                }
            }
            try Joint(style("", "Spine"), restPoseTransform: at(0, limb)) {
                try ["Left", "Right"].map { side in
                    try Joint(style(side, "Arm"), restPoseTransform: at(side == "Left" ? 0.2 : -0.2, 0)) {
                        try Joint(style(side, "ForeArm"), restPoseTransform: at(0, -limb / 2))
                    }
                }
            }
        })
    }

    @Test func retargetsByName() throws {
        let source = try ActionTests.body({ "mixamorig:" + $0 + $1 }, limb: 1)
        let names = ["Hips": "pelvis", "UpLeg": "thigh", "Leg": "calf", "Foot": "foot", "Spine": "spine_01", "Arm": "upperarm", "ForeArm": "lowerarm"]
        let target = try ActionTests.body({ names[$1]! + ($0.isEmpty ? "" : "_" + $0.prefix(1).lowercased()) }, limb: 2)
        let match = try RetargetingConfiguration.automatchBiped(source, to: target)
        #expect(match.matches["thigh_l"] == "mixamorig:LeftUpLeg" && match.matches["lowerarm_r"] == "mixamorig:RightForeArm")
        let kick = Quaternion(angle: 1, around: SIMD3(1, 0, 0))
        let animation = SampledAnimation<JointTransforms>(jointNames: ["mixamorig:Hips", "mixamorig:LeftUpLeg"], frames: [[
            Transform(scale: .one, rotation: .identity, translation: SIMD3(0, 2, 1)),
            Transform(scale: .one, rotation: kick, translation: SIMD3(0.1, 0, 0)),
        ]])
        let made = try #require(try animation.processAndCreateAnimation(retargeting: match) as? SampledAnimation<JointTransforms>)
        let thigh = try #require(made.jointNames.firstIndex(of: "thigh_l")), calf = try #require(made.jointNames.firstIndex(of: "calf_l"))
        #expect(near(made.frames[0][thigh].rotation, kick.vector) && near(made.frames[0][calf].rotation, SIMD4(0, 0, 0, 1)))
        // Twice the size, it goes twice as far.
        #expect(near(made.frames[0][0].translation, SIMD3(0, 4, 2), 0.02), "\(made.frames[0][0].translation)")
        let stump = try SkeletonResource(named: "s", rootJoint: .init("hips"))
        #expect(throws: (any Error).self) { try RetargetingConfiguration.automatchBiped(source, to: stump) }
        #expect(throws: (any Error).self) { try SkeletonResource.Joint("a") { try .init("a") } }
    }
}

/// Inverse kinematics.
@MainActor
@Suite struct IKTests {

    /// Four joints, each a metre above the last.
    static let skeleton = MeshResource.Skeleton(id: "s", joints: (0..<4).map { index in
        .init(name: "j\(index)", parentIndex: index == 0 ? nil : index - 1,
              inverseBindPoseMatrix: Matrix4x4(translation: SIMD3(0, -Float(index), 0)),
              restPoseTransform: Transform(scale: .one, rotation: .identity, translation: SIMD3(0, index == 0 ? 0 : 1, 0)))
    })

    static let rest = Dictionary(uniqueKeysWithValues: skeleton.joints.map { ($0.name, $0.restPoseTransform) })

    /// Where each joint comes to be in the skeleton's space.
    func solved(_ edit: (inout IKRig) -> Void, from pose: [String: Transform] = rest,
                _ set: (IKComponent.Solver) -> Void) throws -> [Transform] {
        var rig = try IKRig(for: IKTests.skeleton)
        edit(&rig)
        let component = IKComponent(resource: try IKResource(rig: rig))
        let solver = try #require(component.solvers.first)
        set(solver)
        let joints = solver.solve(pose)
        var above = Matrix4x4.identity
        return (0..<4).map { index in
            above = above * joints["j\(index)"]!.matrix
            return Transform(matrix: above)
        }
    }

    func pull(_ solver: IKComponent.Solver, _ name: String, to target: SIMD3<Float>, _ weight: Float = 1) {
        solver.constraints[name]!.target.translation = target
        solver.constraints[name]!.animationOverrideWeight = (weight, weight)
    }

    @Test func rigsBeginAsApples() throws {
        var rig = try IKRig(for: IKTests.skeleton)
        #expect(rig.maxIterations == 120 && rig.globalFkWeight == 1 && rig.globalLimitsWeight == 1)
        #expect(rig.joints.count == 4 && rig.joints["j2"]?.parentID == rig.joints["j1"]?.id)
        #expect(rig.joints.set(IKRig.Joint(name: "new")) == nil && rig.joints.count == 4)
        rig.joints.forEach(descendantOf: "j1") { $0.active = false }
        #expect(rig.joints.map(\.active) == [true, true, false, false])
        rig.constraints = [.point(named: "e", on: "none")]
        #expect(throws: (any Error).self) { try IKResource(rig: rig) }
        rig.constraints = [.parent(named: "e", on: "j3")]
        let component = IKComponent(resource: try IKResource(rig: rig))
        let constraint = try #require(component.solvers.first?.constraints["e"])
        #expect(constraint.target.translation == SIMD3(0, 3, 0) && constraint.animationOverrideWeight == (0, 0))
        #expect(constraint.demands == [.position, .orientation])
    }

    @Test func reachesItsTarget() throws {
        let target = SIMD3<Float>(1.5, 1.5, 0)
        let point = { (rig: inout IKRig) in rig.constraints = [.point(named: "e", on: "j3")] }
        let reached = try solved(point) { pull($0, "e", to: target) }
        #expect((reached[3].translation - target).length < 1e-2, "\(reached[3].translation)")
        #expect(abs((reached[2].translation - reached[1].translation).length - 1) < 1e-4)
        // Held where it's animated until told otherwise, and half way for half the weight.
        #expect(try solved(point) { $0.constraints["e"]!.target.translation = target }[3].translation == SIMD3(0, 3, 0))
        let half = try solved(point) { pull($0, "e", to: target, 0.5) }[3].translation
        #expect((half - SIMD3(0.75, 2.25, 0)).length < 1e-2, "\(half)")
        // Straight down its own line, it has to bend.
        let down = try solved(point) { pull($0, "e", to: SIMD3(0, 1.5, 0)) }[3].translation
        #expect((down - SIMD3(0, 1.5, 0)).length < 2e-2, "\(down)")
        // Out of reach, it points there.
        let far = try solved(point) { pull($0, "e", to: SIMD3(9, 0, 0)) }[3].translation
        #expect((far - SIMD3(3, 0, 0)).length < 0.1, "\(far)")
        // Only the joint just above may turn.
        let near = try solved({ point(&$0); $0.constraints["e"]!.positionDemand!.influenceDepthMaxJointCount = 1 }) { pull($0, "e", to: target) }
        #expect((near[2].translation - SIMD3(0, 2, 0)).length < 1e-4)
    }

    @Test func turnsAndLooks() throws {
        let turn = Quaternion(angle: -1.57, around: SIMD3(0, 0, 1))
        let held = try solved({ $0.constraints = [.parent(named: "e", on: "j3")] }) {
            pull($0, "e", to: SIMD3(1.5, 1.5, 0))
            $0.constraints["e"]!.target.rotation = turn
        }
        #expect((held[3].translation - SIMD3(1.5, 1.5, 0)).length < 1e-2)
        #expect(abs(held[3].rotation.act(SIMD3(0, 1, 0)).dot(turn.act(SIMD3(0, 1, 0))) - 1) < 1e-3)
        let looking = try solved({ $0.constraints = [.lookAtAbsolute(named: "e", on: "j3", lookingAlong: SIMD3(0, 1, 0))] }) {
            $0.constraints["e"]!.lookAtTargetPosition = SIMD3(5, 3, 0)
            $0.constraints["e"]!.animationOverrideWeight = (1, 1)
        }
        #expect(abs(looking[3].rotation.act(SIMD3(0, 1, 0)).dot((SIMD3(5, 3, 0) - looking[3].translation).normalized) - 1) < 1e-3)
    }

    @Test func keepsToLimitsAndStiffness() throws {
        let target = SIMD3<Float>(1.5, 1.5, 0)
        let point = { (rig: inout IKRig) in rig.constraints = [.point(named: "e", on: "j3")] }
        let limited = try solved({
            point(&$0)
            for name in ["j0", "j1", "j2"] {
                $0.joints[name]!.limits = .init(boneAxis: .y, minimumAngles: SIMD3(repeating: -0.2), maximumAngles: SIMD3(repeating: 0.2))
            }
        }) { pull($0, "e", to: target) }
        var above = Quaternion.identity
        for joint in limited.dropLast() {
            #expect((above.inverse * joint.rotation).normalized.turnAngle < 0.21)
            above = joint.rotation
        }
        func turned(_ places: [Transform]) -> Float { (places[0].rotation.inverse * places[1].rotation).normalized.turnAngle }
        let free = try solved(point) { pull($0, "e", to: target) }
        let stiff = try solved({ point(&$0); $0.joints["j1"]!.rotationStiffness = SIMD3(repeating: 100) }) { pull($0, "e", to: target) }
        #expect(turned(stiff) < turned(free) / 4, "\(turned(stiff)) \(turned(free))")
        #expect((stiff[3].translation - target).length < 1e-2)
    }

    @Test func bendsTowardItsPole() throws {
        let bent = IKTests.rest.merging(["j1": Transform(scale: .one, rotation: Quaternion(angle: 0.8, around: SIMD3(0, 0, 1)), translation: SIMD3(0, 1, 0)),
                                         "j2": Transform(scale: .one, rotation: Quaternion(angle: -1.6, around: SIMD3(0, 0, 1)), translation: SIMD3(0, 1, 0))]) { $1 }
        let before = try solved({ _ in }, from: bent) { _ in }
        #expect(before[2].translation.x < -0.5)
        let places = try solved({
            var pole = IKRig.Constraint.point(named: "p", on: "j2")
            pole.positionDemand!.mode = .poleVector
            $0.constraints = [pole]
        }, from: bent) { pull($0, "p", to: SIMD3(0, 2, 5)) }
        #expect(places[2].translation.z > 0.5 && abs(places[2].translation.x) < 0.05, "\(places[2].translation)")
        #expect((places[3].translation - before[3].translation).length < 1e-2)
    }

    @Test func posesWhatIsDrawn() throws {
        let entity = ModelEntity(mesh: try MeshContentsTests.arm())
        var rig = try IKRig(for: #require(entity.model?.mesh.contents.skeletons["s"]))
        rig.constraints = [.orient(named: "e", on: "b")]
        entity.components.set(IKComponent(resource: try IKResource(rig: rig)))
        let constraint = try #require(entity.components[IKComponent.self]?.solvers.first?.constraints["e"])
        constraint.animationOverrideWeight = (1, 1)
        constraint.target.rotation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        let top = try #require(entity.drawnMesh(entity.model!.mesh).mesh.positions.last)
        #expect((top - SIMD3(-1, 1, 0)).length < 1e-2, "\(top)")
        #expect(entity.jointTransforms[1].rotation == .identity)
    }
}

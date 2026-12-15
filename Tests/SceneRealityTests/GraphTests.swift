import Foundation
import SceneCore
@testable import SceneReality
import Testing

/// Behaviour trees and animation graphs.
@MainActor
@Suite struct GraphTests {

    let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
    let root = AnchorEntity(world: SIMD3<Float>(0, 0, 0))

    init() { view.scene.addAnchor(root) }

    func step(_ time: TimeInterval = 0.1) { view.scene.update(deltaTime: time) }

    func data(_ json: String) -> Data { Data(json.utf8) }

    // MARK: Behaviour trees

    struct Knock: BehaviorTreeAction, Codable {
        typealias EventParameterType = Never
        var times: Int
        var animatedValueType: (any AnimatableData.Type)? { nil }
    }

    final class Log { var lines: [String] = [] }

    @Test func treesSayWhatIsWrong() {
        #expect(BehaviorTreeResource.validate(definition: data("")).count == 1)
        #expect(BehaviorTreeResource.validate(definition: data("{}")) == ["A root node is required"])
        #expect(BehaviorTreeResource.validate(definition: data(#"{"nodes":[{"Root":{"id":0,"input":1}}]}"#)) == ["Node 0 uses node 1, which there isn't"])
        #expect(BehaviorTreeResource.validate(definition: data(#"{"nodes":[{"Root":{"id":0,"input":1}},{"Inverter":{"id":1,"input":1}}]}"#)) == ["Node 1 is below itself"])
        #expect(BehaviorTreeResource.validate(definition: data(#"{"nodes":[{"Root":{"id":0,"input":1}},{"Condition":{"id":1,"parameter":"x"}}]}"#)) == ["Node 1 uses the parameter \"x\", which there isn't"])
        #expect(BehaviorTreeResource.validate(definition: data(#"{"nodes":[{"Nothing":{"id":0}}]}"#)) == ["Node 0, Nothing: There's no such type of node"])
        #expect(throws: (any Error).self) { try BehaviorTreeResource(definition: data("{}")) }
    }

    @Test func treesChooseAndWait() throws {
        Knock.unsubscribeAll()
        defer { Knock.unsubscribeAll() }
        let log = Log()
        Knock.registerAction()
        Knock.subscribe(to: .started) { (event: ActionEvent<Knock>) -> Void in log.lines.append("knock \(event.action.times) \(event.entity?.name ?? "")") }
        Knock.subscribe(to: .updated) { event -> ActionResult in
            event.entity?.parameters["open", Bool.self]?.value == true ? .success : .running
        }
        let tree = try BehaviorTreeResource(definition: data(#"""
        {"parameters":[{"Bool":{"name":"near","value":false}},{"Bool":{"name":"open"}},{"Float":{"name":"done","value":0}}],
         "nodes":[{"Root":{"id":0,"input":1}},
                  {"Selector":{"id":1,"inputs":[2,6]}},
                  {"Sequence":{"id":2,"inputs":[3,4,5]}},
                  {"Condition":{"id":3,"parameter":"near"}},
                  {"Action":{"id":4,"action":"Knock","value":{"times":3}}},
                  {"SetParameter":{"id":5,"parameter":"done","value":1.5}},
                  {"Wait":{"id":6,"duration":0.15}}]}
        """#))
        #expect(tree.parameterNames == ["near", "open", "done"])
        let entity = Entity()
        entity.name = "guest"
        entity.components.set(BehaviorTreeComponent(behaviorTree: tree, availableBehaviorTrees: [:]))
        root.addChild(entity)
        step(); step(); step()
        #expect(log.lines.isEmpty && entity.parameters["done", Float.self]?.value == 0)
        entity.parameters["near"] = BindableValue(true)
        for _ in 0..<4 { step() }
        #expect(log.lines == ["knock 3 guest"])
        entity.parameters["open"] = BindableValue(true)
        step(); step()
        #expect(entity.parameters["done", Float.self]?.value == 1.5)
    }

    @Test func treesRunTogetherOverAndInOthers() throws {
        func tree(_ nodes: String) throws -> BehaviorTreeResource {
            try BehaviorTreeResource(definition: data(#"{"parameters":[{"Int":{"name":"n","value":0}}],"nodes":[{"Root":{"id":0,"input":1}},"# + nodes + "]}"))
        }
        func result(_ nodes: String, _ available: [String: BehaviorTreeResource] = [:]) throws -> [ActionResult] {
            let entity = Entity()
            root.addChild(entity)
            let made = try tree(nodes)
            made.definition.storeParameters(on: entity)
            let runner = BehaviorRunner(made)
            return (0..<4).map { _ in runner.run(on: entity, 0.1, available) }
        }
        let waits = #"{"Wait":{"id":2,"duration":0.15}},{"Wait":{"id":3,"duration":0.35}}"#
        #expect(try result(#"{"Parallel":{"id":1,"inputs":[2,3]}},"# + waits) == [.running, .running, .running, .success])
        #expect(try result(#"{"Parallel":{"id":1,"inputs":[2,3],"succeeds":1}},"# + waits) == [.running, .success, .running, .success])
        #expect(try result(#"{"Inverter":{"id":1,"input":2}},{"Wait":{"id":2,"duration":0}}"#) == [.failure, .failure, .failure, .failure])
        #expect(try result(#"{"Repeat":{"id":1,"input":2,"count":3}},{"Wait":{"id":2,"duration":0}}"#) == [.running, .running, .success, .running])
        let inner = try tree(#"{"Wait":{"id":1,"duration":0.15}}"#)
        #expect(try result(#"{"SubTree":{"id":1,"name":"in"}}"#, ["in": inner]) == [.running, .success, .running, .success])
        #expect(try result(#"{"SubTree":{"id":1,"name":"out"}}"#) == [.failure, .failure, .failure, .failure])
        #expect(try result(#"{"Action":{"id":1,"action":"SetEntityEnabledAction","value":{"targetEntity":{"path":[]},"isEnabled":true},"duration":0.1}}"#).contains(.running))
    }

    // MARK: Animation graphs

    /// Two joints, "a" and, a metre up it, "b", as `MeshContentsTests.arm` has.
    func skeleton() throws -> SkeletonResource {
        try SkeletonResource(named: "s", rootJoint: .init("a") {
            try .init("b", restPoseTransform: Transform(scale: .one, rotation: .identity, translation: SIMD3(0, 1, 0)))
        }, animationEvaluation: .init(blendMasks: [.init(name: "top", jointWeights: ["b": 1])]))
    }

    /// Joint "b" from one height to another over a second.
    func lift(_ from: Float, _ to: Float, aside: Float = 0) throws -> AnimationResource {
        func pose(_ height: Float) -> JointTransforms {
            [Transform(scale: .one, rotation: .identity, translation: SIMD3(aside, 0, 0)),
             Transform(scale: .one, rotation: .identity, translation: SIMD3(0, height, 0))]
        }
        return try .generate(with: FromToByAnimation<JointTransforms>(jointNames: ["a", "b"], from: pose(from), to: pose(to), duration: 1,
                                                                      bindTarget: .jointTransforms))
    }

    func posed(_ json: String, _ clips: [Int: AnimationResource]) throws -> ModelEntity {
        let graph = try AnimationGraphResource(definition: data(json), nodeResourceMapping: clips, skeletonResource: skeleton())
        let entity = ModelEntity(mesh: try MeshContentsTests.arm())
        entity.components.set(AnimationGraphComponent(graph: graph))
        root.addChild(entity)
        return entity
    }

    func height(_ entity: ModelEntity) -> Float { entity.jointTransforms[1].translation.y }

    @Test func graphsBlend() throws {
        let blend = try posed(#"""
        {"parameters":[{"Float":{"name":"speed","value":0.25}}],
         "nodes":[{"Root":{"id":0,"input":1}},{"Blend1D":{"id":1,"inputs":[2,3],"positions":[0,1],"parameter":"speed"}},
                  {"Clip":{"id":2,"name":"walk"}},{"Clip":{"id":3,"name":"run"}}]}
        """#, [2: try lift(0, 0), 3: try lift(4, 4)])
        step()
        #expect(abs(height(blend) - 1) < 1e-4)
        blend.parameters["speed"] = BindableValue(Float(0.75))
        step()
        #expect(abs(height(blend) - 3) < 1e-4)
        let component = try #require(blend.components[AnimationGraphComponent.self])
        #expect(component.activeClipNodes.map(\.name) == ["walk", "run"] && component.activeClipNodes.map(\.wasReset) == [false, false])
        #expect(abs(component.activeClipNodes[0].currentCycle - 0.1) < 1e-4 && component.activeNodes.count == 4)

        let masked = try posed(#"""
        {"nodes":[{"Root":{"id":0,"input":1}},{"Mask":{"id":1,"input":2,"overlay":3,"mask":"top","weight":0.5}},
                  {"RestPose":{"id":2}},{"Clip":{"id":3}}]}
        """#, [3: try lift(5, 5, aside: 7)])
        step()
        #expect(abs(height(masked) - 3) < 1e-4 && masked.jointTransforms[0].translation.x == 0)

        let added = try posed(#"""
        {"nodes":[{"Root":{"id":0,"input":1}},{"Additive":{"id":1,"input":2,"addition":3}},{"Clip":{"id":2}},{"Clip":{"id":3}}]}
        """#, [2: try lift(2, 2), 3: try lift(4, 4)])
        step()
        #expect(abs(height(added) - 5) < 1e-4)
    }

    @Test func statesChange() throws {
        let entity = try posed(#"""
        {"parameters":[{"Bool":{"name":"go"}}],
         "nodes":[{"Root":{"id":0,"input":1}},
                  {"StateMachine":{"id":1,"name":"m","states":[{"name":"still","input":2},{"name":"jump","input":3,"tags":["air"]}],
                   "transitions":[{"from":0,"to":1,"duration":0.2,"conditions":[{"parameter":"go"}]},{"from":1,"to":0,"atEnd":true}]}},
                  {"Clip":{"id":2}},{"Clip":{"id":3,"loops":false}}]}
        """#, [2: try lift(1, 1), 3: try lift(3, 3)])
        func machine() -> AnimationGraphComponent.ActiveStateMachineNode { entity.components[AnimationGraphComponent.self]!.activeStateMachineNodes[0] }
        step(); step()
        #expect(height(entity) == 1 && machine().currentState == 0 && machine().previousState == -1)
        entity.parameters["go"] = BindableValue(true)
        step()
        entity.parameters["go"] = BindableValue(false)
        #expect(height(entity) == 1 && machine().currentState == 1 && machine().lastTransition == 0)
        #expect(entity.components[AnimationGraphComponent.self]!.activeTags.map(\.name) == ["air"])
        step()
        #expect(abs(height(entity) - 2) < 1e-4)
        step()
        #expect(abs(height(entity) - 3) < 1e-4)
        for _ in 0..<12 { step() }
        #expect(height(entity) == 1 && machine().currentState == 0 && machine().lastTransition == 1)
    }

    @Test func graphsSayWhatIsWrong() throws {
        let clip = data(#"{"nodes":[{"Root":{"id":0,"input":1}},{"Clip":{"id":1}}]}"#)
        #expect(AnimationGraphResource.validate(definition: clip, skeletonResource: try skeleton()) == ["Clip node 1 has no animation"])
        #expect(AnimationGraphResource.validate(definition: clip, nodeResourceMapping: [1: try lift(0, 1)], skeletonResource: try skeleton()) == [])
        let mask = data(#"{"nodes":[{"Root":{"id":0,"input":1}},{"Mask":{"id":1,"input":2,"overlay":2,"mask":"no"}},{"RestPose":{"id":2}}]}"#)
        #expect(AnimationGraphResource.validate(definition: mask, skeletonResource: try skeleton()) == ["The skeleton has no blend mask \"no\""])
    }
}

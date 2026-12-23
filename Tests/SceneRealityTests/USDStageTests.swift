import Foundation
import Testing
@testable import SceneReality
import SceneRealityPhysics
@testable import SceneRealityUSD
import SceneUSDKit

/// `USDStageComponent`, against what Apple's was measured to do on a Mac.
@MainActor
@Suite struct USDStageTests {

    static let text = """
        #usda 1.0
        (
         defaultPrim = "World"
         upAxis = "Z"
         metersPerUnit = 0.01
         startTimeCode = 12
         endTimeCode = 24
        )
        def Xform "World"
        {
         def Cube "A"
         {
          double size = 100
          double3 xformOp:translate = (0, 0, 0)
          double3 xformOp:translate.timeSamples = { 0: (100, 0, 0), 24: (300, 0, 0) }
          uniform token[] xformOpOrder = ["xformOp:translate"]
         }
         def Cube "B"
         {
          double size = 100
         }
         def Cube "Guide"
         {
          double size = 9000
          uniform token purpose = "guide"
         }
        }
        """

    func scene(_ component: USDStageComponent?) -> (SceneReality.Scene, Entity) {
        let scene = SceneReality.Scene(), anchor = AnchorEntity(world: .zero), entity = Entity()
        scene.addAnchor(anchor)
        anchor.addChild(entity)
        if let component { entity.components.set(component) }
        return (scene, entity)
    }

    func right(_ entity: Entity) -> Float { entity.visualBounds(relativeTo: nil).max.x }

    @Test func drawsAtATime() async throws {
        let stage = try USDStage(string: Self.text)
        var component = await USDStageComponent(stage)
        #expect(component.rendersAutomatically && component.allowsHitTesting && component.stage != nil)
        let (scene, entity) = scene(component)
        #expect(await USDStageComponent.waitForRenderCompletion(on: entity).status == .completed)
        // One entity holds one for each mesh, in metres, y up.
        #expect(entity.children.count == 1)
        let models = Array(entity.children[0].children)
        #expect(models.count == 2)
        #expect(abs(models[0].transform.scale.x - 0.01) < 1e-5)
        #expect(abs(models[0].transform.rotation.real - 0.70710677) < 1e-5)
        // The default time shows the first samples, not the default value, nor the stage's start.
        #expect(abs(right(entity) - 1.5) < 1e-4)
        for (time, expected) in [(0.0, 1.5), (12, 2.5), (100, 3.5)] as [(Double, Float)] {
            component.timeCode = USDStage.TimeCode(time)
            entity.components.set(component)
            scene.update(deltaTime: 1 / 60)
            #expect(abs(right(entity) - expected) < 1e-4)
        }
        entity.components.remove(USDStageComponent.self)
        scene.update(deltaTime: 1 / 60)
        #expect(entity.children.isEmpty)
    }

    @Test func followsEdits() async throws {
        let stage = try USDStage(string: Self.text), (scene, entity) = scene(await USDStageComponent(stage))
        scene.update(deltaTime: 1 / 60)
        _ = stage.prim(at: "/World/A").attribute(named: "size").setValue(200.0)
        #expect(abs(right(entity) - 1.5) < 1e-4)
        scene.update(deltaTime: 1 / 60)
        #expect(abs(right(entity) - 2) < 1e-4)
        #expect(entity.children.count == 1)
        _ = stage.definePrim(at: "/World/C", type: "Sphere")
        scene.update(deltaTime: 1 / 60)
        #expect(entity.children[0].children.count == 3)
    }

    @Test func rendersWhenAsked() async throws {
        let stage = try USDStage(string: Self.text), (scene, entity) = scene(nil)
        #expect(await USDStageComponent.render(stage, to: entity).status == .failed)
        #expect(await USDStageComponent.waitForRenderCompletion(on: entity).status == .failed)
        entity.components.set(USDStageComponent())
        #expect(entity.components[USDStageComponent.self]?.rendersAutomatically == false)
        scene.update(deltaTime: 1 / 60)
        #expect(entity.children.isEmpty)
        #expect(await USDStageComponent.render(stage, to: entity, at: 24).status == .completed)
        #expect(entity.components[USDStageComponent.self]?.timeCode == 24)
        #expect(abs(right(entity) - 3.5) < 1e-4)
        _ = stage.prim(at: "/World/A").attribute(named: "size").setValue(200.0)
        scene.update(deltaTime: 1 / 60)
        #expect(abs(right(entity) - 3.5) < 1e-4)
        // One that draws by itself can't be told to.
        entity.components.set(await USDStageComponent(stage))
        #expect(await USDStageComponent.render(stage, to: entity).status == .failed)
    }

    @Test func hitsMeshesWhenAllowed() async throws {
        let stage = try USDStage(string: Self.text)
        for allowed in [true, false] {
            let (scene, entity) = scene(await USDStageComponent(stage, allowsHitTesting: allowed))
            for _ in 0..<2 { scene.update(deltaTime: 1 / 60) }
            let hits = scene.raycast(origin: [0, 0, 5], direction: [0, 0, -1], length: 20)
            #expect(hits.count == (allowed ? 1 : 0))
            if let hit = hits.first { #expect(abs(hit.position.z - 0.5) < 1e-3) }
            #expect(entity.children[0].children.allSatisfy { $0.components.has(CollisionComponent.self) == allowed })
        }
    }

    @Test func clonesDrawTheirOwn() async throws {
        let stage = try USDStage(string: Self.text), (scene, entity) = scene(await USDStageComponent(stage))
        scene.update(deltaTime: 1 / 60)
        let copy = entity.clone(recursive: true)
        entity.parent?.addChild(copy)
        scene.update(deltaTime: 1 / 60)
        #expect(copy.children.count == 1 && copy.children[0].children.count == 2)
    }

    @Test func hidesOverTime() async throws {
        let stage = try USDStage(string: Self.text.replacingOccurrences(of: "double size = 100\n }", with: """
            double size = 100
              token visibility.timeSamples = { 0: "inherited", 30: "invisible" }
             }
            """))
        let (scene, entity) = scene(await USDStageComponent(stage, timeCode: 29))
        scene.update(deltaTime: 1 / 60)
        #expect(entity.children[0].children.map(\.isEnabled) == [true, true])
        entity.components[USDStageComponent.self]?.timeCode = 30
        scene.update(deltaTime: 1 / 60)
        #expect(entity.children[0].children.map(\.isEnabled) == [true, false])
    }

    @Test func comparesAndIsNotSaved() async throws {
        let stage = try USDStage(string: Self.text), other = try USDStage(string: Self.text)
        let component = await USDStageComponent(stage, timeCode: 0)
        #expect(component == (await USDStageComponent(stage, timeCode: 0)))
        #expect(component != (await USDStageComponent(other, timeCode: 0)))
        #expect(component != (await USDStageComponent(stage, timeCode: 3)))
        #expect(component != (await USDStageComponent(stage, timeCode: 0, allowsHitTesting: false)))
        #expect(USDStageComponent() == USDStageComponent())
        #expect(throws: (any Error).self) { try JSONEncoder().encode(component) }
    }

    /// Prims' places, which visionOS alone has as coordinate spaces.
    @Test func placesPrims() async throws {
        let (_, entity) = scene(await USDStageComponent(try USDStage(string: Self.text), timeCode: 12.0))
        func place(_ path: USDLayer.Path, _ time: USDStage.TimeCode? = nil) throws -> SIMD3<Float> {
            try USDStageComponent.placement(of: path, on: entity, timeCode: time).transformPoint(SIMD3(0, 0, 100))
        }
        // A hundred units up z is a metre up y.
        let places = [try place("/World/A"), try place("/World/A", 24.0), try place("/World/A", .default), try place("/")]
        for (place, x) in zip(places, [2, 3, 1, 0] as [Float]) { #expect(distance(place, SIMD3(x, 1, 0)) < 1e-5) }
        #expect(throws: USDRenderError.self) { try place("/World/Gone") }
        entity.components.remove(USDStageComponent.self)
        #expect(throws: USDRenderError.self) { try place("/World/A") }
    }

    private func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { ((a - b) * (a - b)).sum().squareRoot() }
}

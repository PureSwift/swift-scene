#if canImport(SceneReality)
import Foundation
import SceneReality
import SceneRealityPhysics
#else
import Foundation
import RealityKit
#endif

/// Collision shapes, bodies and their defaults, and what raycasts and a view's hit tests find.
@MainActor
enum PhysicsScenarios {
    static func run() -> Observations {
        var o = Observations()

        o.group("defaults") { o in
            o.record("group.default", CollisionGroup.default.rawValue)
            o.record("group.all", CollisionGroup.all.rawValue)
            o.record("group.sceneUnderstanding", CollisionGroup.sceneUnderstanding.rawValue)
            o.record("filter.default", "\(CollisionFilter.default.group.rawValue)/\(CollisionFilter.default.mask.rawValue)")
            o.record("filter.sensor", "\(CollisionFilter.sensor.group.rawValue)/\(CollisionFilter.sensor.mask.rawValue)")

            let body = PhysicsBodyComponent()
            o.record("body.mode", body.mode)
            o.record("body.mass", body.massProperties.mass)
            o.record("body.inertia", body.massProperties.inertia)
            o.record("body.gravity", body.isAffectedByGravity)
            o.record("body.linearDamping", body.linearDamping)
            o.record("body.angularDamping", body.angularDamping)
            o.record("body.ccd", body.isContinuousCollisionDetectionEnabled)

            let collision = CollisionComponent(shapes: [.generateSphere(radius: 1)])
            o.record("collision.mode", collision.mode)
            o.record("collision.static", collision.isStatic)
            o.record("collision.filter", collision.filter.group.rawValue)

            let controller = CharacterControllerComponent()
            o.record("controller.radius", controller.radius)
            o.record("controller.height", controller.height)
            o.record("controller.skinWidth", controller.skinWidth)
            o.record("controller.slopeLimit", controller.slopeLimit)
            o.record("controller.stepLimit", controller.stepLimit)
            o.record("controller.up", controller.upVector)

            o.record("simulation.gravity", PhysicsSimulationComponent().gravity)
        }

        o.group("shapes") { o in
            let box = ShapeResource.generateBox(size: SIMD3(1, 2, 3))
            o.record("box.max", box.bounds.max)
            o.record("capsule.max", ShapeResource.generateCapsule(height: 2, radius: 0.5).bounds.max)
            o.record("sphere.min", ShapeResource.generateSphere(radius: 0.5).bounds.min)
            let tetrahedron = ShapeResource.generateConvex(from: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0),
                                                                  SIMD3(0, 0, 1)])
            o.record("convex.max", tetrahedron.bounds.max)
            let turned = box.offsetBy(rotation: Rotation(angle: .pi / 2, axis: SIMD3(0, 1, 0)), translation: SIMD3(1, 0, 0))
            o.record("offset.min", turned.bounds.min)
            o.record("offset.max", turned.bounds.max)

            let dense = PhysicsMassProperties(shape: box, density: 2)
            o.record("box.density2.mass", dense.mass)
            o.record("box.density2.inertia", dense.inertia)
            let ball = PhysicsMassProperties(shape: .generateSphere(radius: 1), mass: 3)
            o.record("sphere.mass3.inertia", ball.inertia)
            let capsule = PhysicsMassProperties(shape: .generateCapsule(height: 2, radius: 0.5), density: 1)
            o.record("capsule.density1.mass", capsule.mass)
            o.record("capsule.density1.inertia", capsule.inertia)
            let weighed = PhysicsBodyComponent(shapes: [box], mass: 5)
            o.record("body.mass5.inertia", weighed.massProperties.inertia)
            o.record("body.density1.mass", PhysicsBodyComponent(shapes: [box], density: 1).massProperties.mass)

            let model = ModelEntity(mesh: .generateBox(size: 2))
            model.generateCollisionShapes(recursive: false)
            o.record("generated.count", model.collision?.shapes.count ?? 0)
            o.record("generated.max", model.collision?.shapes.first?.bounds.max ?? .zero)
        }

        let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
        let anchor = AnchorEntity(world: SIMD3<Float>(0, 0, 0))
        let near = ModelEntity(mesh: .generateBox(size: 1))
        near.name = "near"
        near.generateCollisionShapes(recursive: false)
        let far = ModelEntity(mesh: .generateBox(size: 1))
        far.name = "far"
        far.position = SIMD3(0, 0, -5)
        far.generateCollisionShapes(recursive: false)
        let offset = Entity()
        offset.position = SIMD3(0, 0, -1)
        anchor.addChild(near)
        anchor.addChild(far)
        anchor.addChild(offset)
        view.scene.addAnchor(anchor)

        o.group("raycast") { o in
            let all = view.scene.raycast(origin: SIMD3(0, 0, 3), direction: SIMD3(0, 0, -1))
            o.record("all.names", all.map(\.entity.name).joined(separator: ","))
            o.record("all.distances", all.map { Observations.text($0.distance) }.joined(separator: ","))
            if let first = all.first {
                o.record("first.position", first.position)
                o.record("first.normal", first.normal)
            }
            o.record("nearest.count", view.scene.raycast(origin: SIMD3(0, 0, 3), direction: SIMD3(0, 0, -1),
                                                         query: .nearest).count)
            o.record("short.count", view.scene.raycast(origin: SIMD3(0, 0, 3), direction: SIMD3(0, 0, -1),
                                                       length: 2).count)
            o.record("masked.count", view.scene.raycast(origin: SIMD3(0, 0, 3), direction: SIMD3(0, 0, -1),
                                                        mask: CollisionGroup(rawValue: 2)).count)
            let segment = view.scene.raycast(from: SIMD3(0, 0, -2), to: SIMD3(0, 0, -10))
            o.record("segment.names", segment.map(\.entity.name).joined(separator: ","))
            o.record("segment.distance", segment.first?.distance ?? -1)
            let relative = view.scene.raycast(origin: SIMD3(0, 0, -1), direction: SIMD3(0, 0, -1), relativeTo: offset)
            o.record("relative.position", relative.first?.position ?? .zero)
            o.record("relative.distance", relative.first?.distance ?? -1)
        }

        o.group("view") { o in
            if let ray = view.ray(through: CGPoint(x: 8, y: 8)) {
                o.record("center.origin", ray.origin)
                o.record("center.direction", ray.direction)
            }
            if let ray = view.ray(through: CGPoint(x: 0, y: 8)) {
                o.record("left.direction", ray.direction)
            }
            let hits = view.hitTest(CGPoint(x: 8, y: 8), query: .all, mask: .all)
            o.record("hitTest.names", hits.map(\.entity.name).joined(separator: ","))
            o.record("hitTest.distance", hits.first?.distance ?? -1)
            o.record("entityAt.center", view.entity(at: CGPoint(x: 8, y: 8))?.name ?? "nil")
            o.record("entityAt.corner", view.entity(at: CGPoint(x: 0, y: 0))?.name ?? "nil")
            o.record("entitiesAt.center", view.entities(at: CGPoint(x: 8, y: 8)).map(\.name).joined(separator: ","))
        }
        return o
    }
}

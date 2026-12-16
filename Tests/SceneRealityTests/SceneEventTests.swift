import Foundation
import Observation
import Testing
@testable import SceneReality
import SceneCore
#if canImport(Combine)
import Combine
#endif

@Suite("Scene events, observation and synchronization")
@MainActor
struct SceneEventTests {

    struct Marker: Component { var value = 0 }
    struct Passing: TransientComponent { var value = 0 }

    @Test("Components' events say what happened, to whom, and only to those who asked for the type")
    func componentEvents() {
        let scene = Scene(), anchor = AnchorEntity(), entity = Entity()
        scene.addAnchor(anchor)
        var log: [String] = []
        scene.subscribe(to: ComponentEvents.DidAdd.self, componentType: Marker.self) { log.append("add \($0.entity.name)") }
        scene.subscribe(to: ComponentEvents.DidActivate.self, componentType: Marker.self) { _ in log.append("activate") }
        scene.subscribe(to: ComponentEvents.DidChange.self, componentType: Marker.self) { log.append("change \($0.componentType)") }
        scene.subscribe(to: ComponentEvents.WillDeactivate.self, componentType: Marker.self) { _ in log.append("deactivate") }
        scene.subscribe(to: ComponentEvents.WillRemove.self, componentType: Marker.self) { _ in log.append("remove") }
        entity.name = "e"
        entity.components.set(Marker())
        #expect(log == [])
        anchor.addChild(entity)
        #expect(log == ["add e", "activate"])
        entity.components.set(Marker(value: 1))
        entity.components.set(OpacityComponent(opacity: 0.5))
        #expect(log == ["add e", "activate", "change Marker"])
        log = []
        entity.isEnabled = false
        entity.isEnabled = true
        #expect(log == ["deactivate", "activate"])
        log = []
        entity.components.remove(Marker.self)
        entity.components.remove(Marker.self)
        #expect(log == ["deactivate", "remove"])
        log = []
        entity.components.set(Marker())
        entity.removeFromParent()
        #expect(log == ["add e", "activate", "deactivate", "remove"])
    }

    @Test("A moved entity's transform is a change of a component")
    func transformChanges() {
        let scene = Scene(), anchor = AnchorEntity(), entity = Entity()
        scene.addAnchor(anchor)
        anchor.addChild(entity)
        var moves = 0
        let subscription = scene.subscribe(to: ComponentEvents.DidChange.self, on: entity, componentType: Transform.self) { _ in moves += 1 }
        entity.position.x = 1
        anchor.position.x = 1
        #expect(moves == 1)
        subscription.cancel()
        entity.position.x = 2
        #expect(moves == 1)
    }

    @Test("Entities activate with their ancestors, and not below a disabled one")
    func activation() {
        let scene = Scene(), anchor = AnchorEntity(), middle = Entity(), leaf = Entity()
        middle.name = "middle"
        leaf.name = "leaf"
        middle.addChild(leaf)
        scene.addAnchor(anchor)
        var log: [String] = []
        scene.subscribe(to: SceneEvents.DidActivateEntity.self) { log.append("+\($0.entity.name)") }
        scene.subscribe(to: SceneEvents.WillDeactivateEntity.self) { log.append("-\($0.entity.name)") }
        scene.subscribe(to: SceneEvents.DidReparentEntity.self) { log.append("\($0.child.name) from \($0.previousParent?.name ?? "nil")") }
        leaf.isEnabled = false
        anchor.addChild(middle)
        #expect(log == ["+middle", "middle from nil"])
        log = []
        leaf.isEnabled = true
        #expect(log == ["+leaf"])
        log = []
        middle.isEnabled = false
        leaf.isEnabled = false
        #expect(log == ["-middle", "-leaf"])
        log = []
        anchor.addChild(leaf)
        #expect(log.contains("leaf from middle"))
    }

    @Test("A subscription can hear another scene, and end with an entity's part in its own")
    func subscriptions() {
        let first = Scene(), second = Scene(), anchor = AnchorEntity(), entity = Entity()
        first.addAnchor(anchor)
        anchor.addChild(entity)
        var updates = 0
        let subscription = first.subscribe(to: SceneEvents.Update.self) { _ in updates += 1 }
        subscription.subscribe(to: second)
        first.update(deltaTime: 0.1)
        second.update(deltaTime: 0.1)
        #expect(updates == 2)
        subscription.storeWhileEntityActive(entity)
        entity.isEnabled = false
        first.update(deltaTime: 0.1)
        second.update(deltaTime: 0.1)
        #expect(updates == 2)
        #expect(first.findEntity(id: entity.id) === entity && second.findEntity(id: entity.id) == nil)
    }

    #if canImport(Combine)
    @Test("A scene publishes its events")
    func publisher() {
        let scene = Scene()
        var total = 0.0
        let sink = scene.publisher(for: SceneEvents.Update.self).sink { total += $0.deltaTime }
        scene.update(deltaTime: 0.25)
        scene.update(deltaTime: 0.5)
        #expect(total == 0.75)
        sink.cancel()
        scene.update(deltaTime: 1)
        #expect(total == 0.75)
    }
    #endif

    @Test("What reads an entity through observable hears of its changes")
    func observation() {
        final class Flag: @unchecked Sendable { var count = 0 }
        let entity = Entity(), flag = Flag()
        func track(_ read: () -> Void) { withObservationTracking(read) { flag.count += 1 } }
        track { _ = entity.observable.position }
        entity.name = "other"
        #expect(flag.count == 0)
        entity.position.x = 2
        #expect(flag.count == 1)
        track { _ = entity.observable.children.count }
        entity.addChild(Entity())
        #expect(flag.count == 2)
        track { _ = entity.observable.components[Marker.self] }
        entity.components.set(Marker())
        #expect(flag.count == 3)
        track { _ = entity.observable.name }
        entity.observable.name = "n"
        #expect(flag.count == 4 && entity.name == "n")
    }

    @Test("Children and anchors are collections that change the hierarchy")
    func collections() {
        let parent = Entity(), other = Entity(), a = Entity(), b = Entity(), c = Entity()
        parent.position.x = 1
        other.position.x = 5
        parent.children.append(contentsOf: [a, b])
        parent.children.insert(contentsOf: [c], beforeIndex: 1)
        #expect(parent.children.map { $0 } == [a, c, b] && parent.children.index(after: 0) == 1)
        other.children.append(c, preservingWorldTransform: true)
        #expect(close(c.position(relativeTo: nil), SIMD3(1, 0, 0)) && close(c.position, SIMD3(-4, 0, 0)))
        parent.children.replaceAll([c], preservingWorldTransforms: true)
        #expect(parent.children.count == 1 && a.parent == nil && close(c.position, .zero))
        parent.children.removeAll { $0 === c }
        #expect(parent.children.isEmpty)
        let scene = Scene(), first = AnchorEntity(), second = AnchorEntity()
        scene.anchors.append(contentsOf: [first])
        scene.anchors.replaceAll([second])
        #expect(scene.anchors.count == 1 && scene.anchors[0] === second && first.scene == nil)
    }

    @Test("Components are a collection, and transient ones stay behind when an entity is cloned")
    func componentSet() throws {
        let entity = Entity()
        entity.components.set(Marker(value: 3))
        entity.components.set(Passing())
        #expect(entity.components.contains { $0 is Marker })
        #expect(entity.components[entity.components.index(before: entity.components.endIndex)] is Passing)
        #expect(Array(entity.components.reversed()).count == entity.components.count)
        let copy = entity.clone(recursive: false)
        #expect(copy.components[Marker.self]?.value == 3 && copy.components[Passing.self] == nil)
        #expect(entity.debugDescription.contains("Marker"))
    }

    @Test("An unshared entity is the app's own")
    func synchronization() {
        let entity = Entity()
        #expect(entity.isOwner && entity.synchronization == nil)
        var result: SynchronizationComponent.OwnershipTransferCompletionResult?
        entity.requestOwnership { result = $0 }
        #expect(result == .granted)
    }

    @Test("Parameters hold values by name, and animations set them as RealityKit's do")
    func parameters() throws {
        let scene = Scene(), anchor = AnchorEntity(), entity = Entity()
        scene.addAnchor(anchor)
        anchor.addChild(entity)
        var value = BindableValue<Float>(1, animatedValue: 5)
        value.value = 7
        #expect(value.value == 5 && value.baseValue == 7)
        entity.parameters["x"] = BindableValue<Float>(2)
        #expect(entity.parameters["x", Float.self]?.value == 2 && entity.parameters["x", String.self] == nil)

        func animation(_ name: String) throws -> AnimationResource {
            try .generate(with: FromToByAnimation<Float>(from: 0, to: 10, duration: 1, bindTarget: .parameter(name)))
        }
        entity.playAnimation(try animation("x"))
        entity.playAnimation(try animation("y"), handoffType: .compose)
        entity.playAnimation(try animation("z"), separateAnimatedValue: true, handoffType: .compose)
        scene.update(deltaTime: 0)
        scene.update(deltaTime: 0.5)
        let x = try #require(entity.parameters["x", Float.self])
        #expect(close(x.baseValue, 5) && x.animatedValue == nil)
        #expect(close(entity.parameters["y", Float.self]?.value ?? 0, 5))
        let z = try #require(entity.parameters["z", Float.self])
        #expect(close(z.value, 5) && z.animatedValue != nil && z.baseValue < 1)
        #expect(entity.bindableValues[.transform, Transform.self]?.value == entity.transform)
        #expect(entity.bindableValues[.opacity, Float.self] == nil)
        let child = Entity(), grandchild = Entity()
        child.name = "k"
        grandchild.name = "kk"
        child.addChild(grandchild)
        entity.addChild(child)
        #expect(entity[BindTarget.entity("k").entity("kk")] === grandchild)
    }
}

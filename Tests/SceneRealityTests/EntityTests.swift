import Foundation
import Testing
@testable import SceneReality
import SceneCore

func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool {
    (a - b).length <= tolerance
}

func close(_ a: Float, _ b: Float, _ tolerance: Float = 1e-4) -> Bool {
    abs(a - b) <= tolerance
}

private struct Health: Component, Equatable {
    var points: Int
}

private struct Tag: Component {}

@Suite("Entities")
@MainActor
struct EntityTests {

    @Test("Children move with their parent's store and keep their order")
    func hierarchy() {
        let root = Entity()
        let a = Entity(), b = Entity(), c = Entity()
        a.name = "a"; b.name = "b"; c.name = "c"
        root.addChild(a)
        root.addChild(c)
        root.children.insert(b, beforeIndex: 1)
        #expect(root.children.map(\.name) == ["a", "b", "c"])
        #expect(a.store === root.store)
        #expect(b.parent === root)

        a.addChild(b)
        #expect(root.children.map(\.name) == ["a", "c"])
        #expect(b.parent === a)
        #expect(root.findEntity(named: "b") === b)

        // An entity can't be put below itself.
        b.addChild(root)
        #expect(root.parent == nil)

        b.removeFromParent()
        #expect(b.parent == nil)
        #expect(a.children.isEmpty)
        root.children.removeAll()
        #expect(root.children.isEmpty)
    }

    @Test("Transforms compose down the hierarchy and convert between entities")
    func transforms() {
        let parent = Entity()
        parent.position = SIMD3(1, 0, 0)
        parent.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        parent.scale = SIMD3(repeating: 2)
        let child = Entity()
        child.position = SIMD3(0, 0, -1)
        parent.addChild(child)

        // -z turned a quarter about y is -x; doubled, from x = 1.
        #expect(close(child.position(relativeTo: nil), SIMD3(-1, 0, 0)))
        #expect(close(child.scale(relativeTo: nil), SIMD3(repeating: 2)))

        child.setPosition(SIMD3(1, 4, 0), relativeTo: nil)
        #expect(close(child.position(relativeTo: nil), SIMD3(1, 4, 0)))
        #expect(close(child.position, SIMD3(0, 2, 0)))

        let other = Entity()
        other.position = SIMD3(0, 4, 0)
        #expect(close(other.convert(position: .zero, from: child), SIMD3(1, 0, 0)))
        // A point in the child's space is scaled by its parent: (0, 1, 0) is 2 above its origin.
        #expect(close(other.convert(position: SIMD3(0, 1, 0), from: child), SIMD3(1, 2, 0)))
        #expect(close(child.convert(position: .zero, to: other), SIMD3(1, 0, 0)))
        #expect(close(other.convert(direction: SIMD3(1, 0, 0), from: parent), SIMD3(0, 0, -2)))
        #expect(close(other.convert(normal: SIMD3(1, 0, 0), from: parent), SIMD3(0, 0, -0.5)))

        child.setScale(SIMD3(repeating: 1), relativeTo: nil)
        #expect(close(child.scale(relativeTo: nil), SIMD3(repeating: 1)))
        child.setOrientation(.identity, relativeTo: nil)
        #expect(close(child.convert(direction: SIMD3(0, 0, -1), to: nil), SIMD3(0, 0, -1)))
    }

    @Test("Adding a child again leaves it where it is, and inserting it puts it before the child that's there")
    func childrenAddedAgain() {
        func order(_ change: (Entity, [Entity]) -> Void) -> String {
            let parent = Entity()
            let children = (0..<4).map { index in
                let child = Entity()
                child.name = "\(index)"
                parent.addChild(child)
                return child
            }
            change(parent, children)
            return parent.children.map(\.name).joined()
        }
        #expect(order { $0.addChild($1[0]) } == "0123")
        #expect(order { $0.children.append(contentsOf: [$1[2], $1[0]]) } == "0123")
        #expect(order { $0.children.insert($1[0], beforeIndex: 2) } == "1023")
        #expect(order { $0.children.insert($1[1], beforeIndex: 2) } == "0123")
        #expect(order { $0.children.insert($1[0], beforeIndex: 4) } == "1230")
        #expect(order { $0.children.insert($1[3], beforeIndex: 0) } == "3012")
    }

    @Test("Under uneven scales, orientations and scales are what RealityKit was measured to give")
    func unevenScales() {
        let parent = Entity(), child = Entity()
        parent.scale = SIMD3(2, 1, 1)
        parent.addChild(child)
        child.orientation = Quaternion(angle: .pi / 4, around: SIMD3(0, 0, 1))
        let turned = child.orientation(relativeTo: nil)
        #expect(close(turned.imag, SIMD3(0, 0, 0.2298), 1e-3))
        child.setScale(SIMD3(1, 1, 1), relativeTo: nil)
        #expect(close(child.scale, SIMD3(0.5, 1, 1)))
        child.setOrientation(Quaternion(angle: 1, around: SIMD3(0, 1, 0)), relativeTo: nil)
        #expect(close(child.orientation.imag, SIMD3(0, 0.589, 0), 1e-3))
        #expect(close(child.scale, SIMD3(0.5, 1, 1)))
        #expect(close(child.orientation(relativeTo: nil).imag, SIMD3(0, sin(0.5), 0), 1e-3))
    }

    @Test("Adding with preservingWorldTransform keeps where the entity is")
    func preservingWorldTransform() {
        let parent = Entity()
        parent.position = SIMD3(5, 0, 0)
        let child = Entity()
        child.position = SIMD3(1, 1, 1)
        parent.addChild(child, preservingWorldTransform: true)
        #expect(close(child.position(relativeTo: nil), SIMD3(1, 1, 1)))
        #expect(close(child.position, SIMD3(-4, 1, 1)))
        child.removeFromParent(preservingWorldTransform: true)
        #expect(close(child.position, SIMD3(1, 1, 1)))
    }

    @Test("look(at:) turns -z toward the target and keeps the scale")
    func look() {
        let entity = Entity()
        entity.scale = SIMD3(repeating: 3)
        entity.look(at: SIMD3(10, 0, 0), from: SIMD3(0, 0, 0), relativeTo: nil)
        #expect(close(entity.convert(direction: SIMD3(0, 0, -1), to: nil).normalized, SIMD3(1, 0, 0)))
        #expect(close(entity.scale, SIMD3(repeating: 3)))
        entity.look(at: SIMD3(0, 5, -1), from: SIMD3(0, 5, 3), relativeTo: nil)
        #expect(close(entity.position, SIMD3(0, 5, 3)))
        #expect(close(entity.convert(direction: SIMD3(0, 0, -1), to: nil).normalized, SIMD3(0, 0, -1)))
    }

    @Test("Components are set, read, replaced and removed by type")
    func components() {
        let entity = Entity()
        #expect(entity.components.count == 1)
        #expect(entity.components.has(Transform.self))
        entity.components.set(Health(points: 3))
        entity.components[Tag.self] = Tag()
        #expect(entity.components[Health.self] == Health(points: 3))
        #expect(entity.components.count == 3)
        entity.components[Health.self]?.points += 1
        #expect(entity.components[Health.self]?.points == 4)

        entity.components.set([Transform(translation: SIMD3(1, 2, 3)), Health(points: 9)])
        #expect(entity.position == SIMD3(1, 2, 3))
        #expect(entity.components[Health.self]?.points == 9)
        #expect(entity.components.count == 3)

        entity.components.remove(Health.self)
        #expect(!entity.components.has(Health.self))
        entity.components.removeAll()
        #expect(entity.components.count == 1)
        let types = entity.components.map { String(describing: type(of: $0)) }
        #expect(types == ["Transform"])
    }

    @Test("Components live in the entity's store")
    func store() {
        let parent = Entity()
        let child = Entity()
        child.components.set(Health(points: 1))
        parent.addChild(child)
        #expect(parent.store[Health.self, child.entityID] == Health(points: 1))
        #expect(parent.store[Parent.self, child.entityID]?.entity == parent.entityID)
    }

    @Test("Clones copy names, state, components and, recursively, children")
    func clones() {
        let model = ModelEntity(mesh: .generateBox(size: 1), materials: [SimpleMaterial()])
        model.name = "box"
        model.isEnabled = false
        model.components.set(Health(points: 5))
        model.addChild(Entity())
        let shallow = model.clone(recursive: false)
        let deep = model.clone(recursive: true)
        #expect(type(of: deep) == ModelEntity.self)
        #expect(deep.name == "box")
        #expect(!deep.isEnabled)
        #expect(deep.components[Health.self] == Health(points: 5))
        #expect(deep.model?.mesh === model.model?.mesh)
        #expect(deep.children.count == 1)
        #expect(shallow.children.isEmpty)
    }

    @Test("Enabled state reaches down the hierarchy")
    func enabled() {
        let parent = Entity()
        let child = Entity()
        parent.addChild(child)
        #expect(child.isEnabledInHierarchy)
        #expect(!child.isActive)
        parent.isEnabled = false
        #expect(!child.isEnabledInHierarchy)
    }

    @Test("Visual bounds take in the models below, in the reference entity's space")
    func visualBounds() {
        let parent = Entity()
        let box = ModelEntity(mesh: .generateBox(size: 2))
        box.position = SIMD3(3, 0, 0)
        parent.addChild(box)
        parent.position = SIMD3(0, 10, 0)
        let local = parent.visualBounds(relativeTo: parent)
        #expect(close(local.min, SIMD3(2, -1, -1)))
        #expect(close(local.max, SIMD3(4, 1, 1)))
        let world = parent.visualBounds(relativeTo: nil)
        #expect(close(world.center, SIMD3(3, 10, 0)))
        #expect(parent.visualBounds(recursive: false, relativeTo: nil).isEmpty)
        #expect(close(world.boundingRadius, SIMD3<Float>(repeating: 1).length))
    }

    @Test("Euler angles make a rotation in RealityKit's order")
    func pitchYawRoll() {
        let transform = Transform(pitch: 0, yaw: .pi / 2, roll: 0)
        #expect(close(transform.rotation.act(SIMD3(0, 0, -1)), SIMD3(-1, 0, 0)))
    }
}

import SceneCore

/// Something attached to a `ModelObject` (`MDLComponent`): a transform, a container of children, or an app's own.
public protocol ModelComponent: AnyObject {}

/// A component that holds objects (`MDLObjectContainerComponent`).
public protocol ModelObjectContainerComponent: ModelComponent {
    var objects: [ModelObject] { get }
    func add(_ object: ModelObject)
    func remove(_ object: ModelObject)
}

extension ModelObjectContainerComponent {
    public var count: Int { objects.count }

    public subscript(index: Int) -> ModelObject? {
        objects.indices.contains(index) ? objects[index] : nil
    }
}

/// The default container (`MDLObjectContainer`). Adding an object twice lists it twice; removing it removes every
/// entry, as in Model I/O.
public final class ModelObjectContainer: ModelObjectContainerComponent, Sequence {

    public private(set) var objects: [ModelObject] = []

    public init() {}

    public func add(_ object: ModelObject) {
        objects.append(object)
    }

    public func remove(_ object: ModelObject) {
        objects.removeAll { $0 === object }
    }

    public func makeIterator() -> IndexingIterator<[ModelObject]> {
        objects.makeIterator()
    }
}

/// A node of an asset's hierarchy (`MDLObject`), with its components and children.
///
/// Model I/O names an object made without a name `Obj` and a running number; this leaves it empty, and Perry, which
/// owns the counter Objective-C apps see, names its objects itself.
open class ModelObject {

    public var name: String
    public weak var parent: ModelObject?
    /// The object this one is an instance of.
    public var instance: ModelObject?
    public var isHidden = false

    private var componentList: [(key: ObjectIdentifier, component: any ModelComponent)] = []
    private var childContainer: (any ModelObjectContainerComponent)?

    public init(name: String = "") {
        self.name = name
    }

    // MARK: Components

    /// Every component, in the order set. The children's container isn't one of them.
    public var components: [any ModelComponent] { componentList.map(\.component) }

    /// The component set for `type`, usually a protocol (`componentConformingToProtocol:`).
    public func component<Component>(for type: Component.Type) -> Component? {
        let key = ObjectIdentifier(type)
        return componentList.first { $0.key == key }?.component as? Component
    }

    /// Sets or, with nil, removes the component for `type` (`setComponent:forProtocol:`).
    public func setComponent<Component>(_ component: Component?, for type: Component.Type) {
        let key = ObjectIdentifier(type)
        if let component, let component = component as? any ModelComponent {
            if let index = componentList.firstIndex(where: { $0.key == key }) {
                componentList[index].component = component
            } else {
                componentList.append((key, component))
            }
        } else {
            componentList.removeAll { $0.key == key }
        }
    }

    /// The transform component.
    public var transform: (any ModelTransformComponent)? {
        get { component(for: (any ModelTransformComponent).self) }
        set { setComponent(newValue, for: (any ModelTransformComponent).self) }
    }

    /// The children's container, made empty when first asked for.
    public var children: any ModelObjectContainerComponent {
        get {
            if let childContainer { return childContainer }
            let container = ModelObjectContainer()
            childContainer = container
            return container
        }
        set { childContainer = newValue }
    }

    /// The children, without making a container.
    public var childList: [ModelObject] { childContainer?.objects ?? [] }

    /// Adds `child` to the children and makes this its parent.
    public func addChild(_ child: ModelObject) {
        children.add(child)
        child.parent = self
    }

    // MARK: Paths

    /// The names from the root, each after a slash: `/a/b`. As in Model I/O, spaces and slashes in a name become
    /// underscores.
    public var path: String {
        (parent?.path ?? "") + "/" + String(name.map { $0 == " " || $0 == "/" ? "_" : $0 })
    }

    /// The descendant at a relative path of names (`b/c`); nil for any other path, including one that starts with a
    /// slash, as in Model I/O.
    public func object(atPath path: String) -> ModelObject? {
        let names = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !names.isEmpty, !names.contains(where: \.isEmpty) else { return nil }
        var current = self
        for name in names {
            guard let next = current.childList.first(where: { $0.name == name }) else { return nil }
            current = next
        }
        return current
    }

    /// Every descendant of `type`, depth first, parents before children.
    public func childObjects<Object: ModelObject>(of type: Object.Type) -> [Object] {
        var result: [Object] = []
        enumerateChildObjects(of: type) { object, _ in result.append(object) }
        return result
    }

    /// Calls `body` with every descendant of `type`, depth first, until it sets its second argument.
    public func enumerateChildObjects<Object: ModelObject>(of type: Object.Type, using body: (Object, inout Bool) -> Void) {
        var stop = false
        func visit(_ object: ModelObject) {
            for child in object.childList {
                if stop { return }
                if let match = child as? Object { body(match, &stop) }
                if stop { return }
                visit(child)
            }
        }
        visit(self)
    }

    // MARK: Bounds

    /// The local transform at `time`; identity without a transform.
    public func localTransform(at time: Double) -> Matrix4x4 {
        transform?.localTransform(at: time) ?? .identity
    }

    /// The object's own geometry's bounds, before its transform; nil for an object with no geometry.
    open func geometryBounds(at time: Double) -> BoundingBox? { nil }

    /// The bounds of the object and its descendants (`boundingBoxAtTime:`); `ModelMesh.emptyBoundingBox` when none
    /// has geometry.
    ///
    /// This follows Model I/O, which isn't the bounds in the parent's space: a child's bounds go through this
    /// object's transform and then the child's own again. The geometry's bounds go through this object's transform.
    public func boundingBox(at time: Double) -> BoundingBox {
        accumulatedBounds(at: time) ?? ModelMesh.emptyBoundingBox
    }

    func accumulatedBounds(at time: Double) -> BoundingBox? {
        var bounds = BoundsAccumulator()
        let local = localTransform(at: time)
        if let geometry = geometryBounds(at: time) { bounds.add(geometry, transformedBy: local) }
        for child in childList {
            if let box = child.accumulatedBounds(at: time) {
                bounds.add(box, transformedBy: child.localTransform(at: time) * local)
            }
        }
        return bounds.box
    }
}

/// Unions boxes by their transformed corners. A box with `min` above `max`, such as the empty box Model I/O reports
/// for a mesh with no referenced vertices, counts as its two corner points, as in Model I/O.
struct BoundsAccumulator {
    private(set) var box: BoundingBox?

    mutating func add(_ point: SIMD3<Float>) {
        if let current = box {
            box = BoundingBox(min: pointwiseMin(current.min, point), max: pointwiseMax(current.max, point))
        } else {
            box = BoundingBox(min: point, max: point)
        }
    }

    mutating func add(_ other: BoundingBox, transformedBy matrix: Matrix4x4 = .identity) {
        for corner in 0..<8 {
            let point = SIMD3(corner & 1 == 0 ? other.min.x : other.max.x, corner & 2 == 0 ? other.min.y : other.max.y,
                              corner & 4 == 0 ? other.min.z : other.max.z)
            add(matrix.transformPoint(point))
        }
    }
}

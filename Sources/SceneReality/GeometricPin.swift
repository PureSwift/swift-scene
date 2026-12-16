import SceneCore

/// A named place on an entity, as RealityKit's `GeometricPin`: where a joint holds it, or another entity attaches.
/// It's a value: changing one changes neither the entity's nor others' copies.
public struct GeometricPin: Hashable {

    public internal(set) weak var entity: Entity?

    public var name: String

    /// The skeleton's joint the offsets are from, which it follows as the joint's posed.
    var skeletalJointName: String?

    /// Where it is in its entity's space.
    public var offsetPosition: SIMD3<Float>

    public var offsetOrientation: Quaternion

    public init(named name: String, offsetPosition: SIMD3<Float> = SIMD3(0, 0, 0), offsetOrientation: Quaternion = .identity) {
        self.name = name
        self.offsetPosition = offsetPosition
        self.offsetOrientation = offsetOrientation
    }

    public init(named name: String, skeletalJointName: String, offsetPosition: SIMD3<Float> = SIMD3(0, 0, 0),
                offsetOrientation: Quaternion = .identity) {
        self.init(named: name, offsetPosition: offsetPosition, offsetOrientation: offsetOrientation)
        self.skeletalJointName = skeletalJointName
    }

    /// Where its joint's posed, in its entity's space: the identity without one, and nil where its entity's mesh has no
    /// joint of the name.
    @MainActor
    private var joint: Matrix4x4? {
        guard let skeletalJointName else { return .identity }
        guard let entity, let skeletons = entity.components[ModelComponent.self]?.mesh.contents.skeletons,
              let poses = (entity.components[SkeletalPosesComponent.self]?.poses).map(entity.solvedPoses) else { return nil }
        for skeleton in skeletons {
            guard var index = skeleton.joints.firstIndex(where: { $0.name == skeletalJointName }),
                  let pose = poses.first(where: { $0.id == skeleton.id }) ?? poses.default else { continue }
            var place = Matrix4x4.identity
            while true {
                let joint = skeleton.joints[index]
                place = (pose[joint.name] ?? joint.restPoseTransform).matrix * place
                guard let parent = joint.parentIndex, parent < index else { return place }
                index = parent
            }
        }
        return nil
    }

    /// Where it is in its entity's space; nil for a joint that isn't there.
    @MainActor public var position: SIMD3<Float>? { joint?.transformPoint(offsetPosition) }

    @MainActor public var orientation: Quaternion? {
        joint.map { (Transform(matrix: $0).rotation * offsetOrientation).normalized }
    }

    /// Where it is in another entity's space, or the scene's; nil without an entity of its own.
    @MainActor
    public func position(relativeTo referenceEntity: Entity?) -> SIMD3<Float>? {
        guard let entity, let position else { return nil }
        return entity.convert(position: position, to: referenceEntity)
    }

    @MainActor
    public func orientation(relativeTo referenceEntity: Entity?) -> Quaternion? {
        guard let entity, let orientation else { return nil }
        return entity.orientation(relativeTo: referenceEntity) * orientation
    }

    public static func == (lhs: GeometricPin, rhs: GeometricPin) -> Bool {
        lhs.entity === rhs.entity && lhs.name == rhs.name && lhs.skeletalJointName == rhs.skeletalJointName
            && lhs.offsetPosition == rhs.offsetPosition && lhs.offsetOrientation == rhs.offsetOrientation
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(entity.map(ObjectIdentifier.init))
        hasher.combine(name)
        hasher.combine(skeletalJointName)
        hasher.combine(offsetPosition)
        hasher.combine(offsetOrientation)
    }
}

/// An entity's pins, as RealityKit's `GeometricPinsComponent`.
public struct GeometricPinsComponent: Component {

    /// The pins, in the order they were added.
    var ordered: [GeometricPin] = []

    public var pins: Set<GeometricPin> { Set(ordered) }

    public init() {}

    public init(pins: [GeometricPin]) {
        ordered = pins
    }

    public subscript(name: String) -> GeometricPin? { ordered.first { $0.name == name } }

    /// Adds a pin, in place of the one with its name.
    public mutating func set(pin: GeometricPin) {
        if let index = ordered.firstIndex(where: { $0.name == pin.name }) { ordered[index] = pin } else { ordered.append(pin) }
    }

    /// Takes the pin with the name out, and returns it.
    @discardableResult
    public mutating func removePin(named name: String) -> GeometricPin? {
        guard let index = ordered.firstIndex(where: { $0.name == name }) else { return nil }
        return ordered.remove(at: index)
    }
}

/// An entity's pins by name, as RealityKit's `EntityGeometricPins`.
@MainActor
public struct EntityGeometricPins: @MainActor Sequence {

    public let entity: Entity

    private var pins: [GeometricPin] {
        get { entity.components[GeometricPinsComponent.self]?.ordered ?? [] }
        nonmutating set { entity.components.set(GeometricPinsComponent(pins: newValue)) }
    }

    public subscript(name: String) -> GeometricPin? { pins.first { $0.name == name } }

    /// Adds a pin, in place of the one with its name.
    @discardableResult
    public func set(named name: String, position: SIMD3<Float> = SIMD3(0, 0, 0),
                    orientation: Quaternion = .identity) -> GeometricPin {
        insert(GeometricPin(named: name, offsetPosition: position, offsetOrientation: orientation))
    }

    /// Adds a pin at a place in another entity's space, or the scene's.
    @discardableResult
    public func set(named name: String, position: SIMD3<Float> = SIMD3(0, 0, 0), orientation: Quaternion = .identity,
                    relativeTo referenceEntity: Entity?) -> GeometricPin {
        let turn = (referenceEntity?.orientation(relativeTo: nil) ?? .identity) * orientation
        return insert(GeometricPin(
            named: name, offsetPosition: entity.convert(position: position, from: referenceEntity),
            offsetOrientation: (entity.orientation(relativeTo: nil).inverse * turn).normalized))
    }

    /// Adds a pin offset from a skeleton's joint.
    @discardableResult
    public func set(named name: String, skeletalJointName: String, position: SIMD3<Float> = SIMD3(0, 0, 0),
                    orientation: Quaternion = .identity) -> GeometricPin {
        insert(GeometricPin(named: name, skeletalJointName: skeletalJointName, offsetPosition: position,
                            offsetOrientation: orientation))
    }

    private func insert(_ pin: GeometricPin) -> GeometricPin {
        var pin = pin
        pin.entity = entity
        var component = entity.components[GeometricPinsComponent.self] ?? GeometricPinsComponent()
        component.set(pin: pin)
        entity.components.set(component)
        return pin
    }

    public func remove(named name: String) {
        pins = pins.filter { $0.name != name }
    }

    public var count: Int { pins.count }

    public var isEmpty: Bool { pins.isEmpty }

    public struct Iterator: IteratorProtocol {
        var pins: IndexingIterator<[GeometricPin]>

        public mutating func next() -> GeometricPin? { pins.next() }
    }

    public func makeIterator() -> Iterator { Iterator(pins: pins.makeIterator()) }
}

/// Attaches an entity to a pin, as RealityKit's `AttachedTransformComponent`: from the scene's next update its
/// transform is relative to the target pin rather than to its parent, and to its source pin when it has one.
public struct AttachedTransformComponent: Component {

    public var target: GeometricPin

    public var source: GeometricPin?

    public init(source: GeometricPin? = nil, target: GeometricPin) {
        self.source = source
        self.target = target
    }

    /// The space the attached entity's transform is in; nil when the target's entity is gone.
    @MainActor
    var space: Matrix4x4? {
        guard let pinned = target.entity, let pin = target.matrix else { return nil }
        let space = pinned.worldMatrix * pin
        return source.map { space * ($0.matrix?.inverted ?? .identity) } ?? space
    }
}

extension GeometricPin {

    /// Its space's matrix, from its entity's: unscaled, as what's attached to a joint isn't scaled by it.
    @MainActor
    var matrix: Matrix4x4? {
        guard let position, let orientation else { return nil }
        return Transform(rotation: orientation, translation: position).matrix
    }
}

extension Scene {

    /// Puts attached entities in the spaces of the pins they're attached to, and back in their parents' once they
    /// aren't.
    func updateAttachments() {
        var found: [Entity] = []
        for entity in performQuery(EntityQuery(where: .has(AttachedTransformComponent.self))) {
            guard let space = entity.components[AttachedTransformComponent.self]?.space else { continue }
            entity.attachedSpace = space
            found.append(entity)
        }
        for entity in attachedEntities where !found.contains(where: { $0 === entity }) { entity.attachedSpace = nil }
        attachedEntities = found
    }
}

extension Entity {

    /// Its pins.
    public var pins: EntityGeometricPins { EntityGeometricPins(entity: self) }

    /// Keeps it at another entity's pin, by one of its own or its origin, from the scene's next update on.
    public func attach(_ source: GeometricPin? = nil, to target: GeometricPin) {
        components.set(AttachedTransformComponent(source: source, target: target))
    }

    /// Moves and turns it so one of its pins meets another, keeping its scale. Returns the change of place, in the
    /// scene's space; nil, with nothing moved, when the target's entity is gone.
    @discardableResult
    public func align(_ originPin: GeometricPin, to targetPin: GeometricPin) -> Matrix4x4? {
        guard let placed = placement(bringing: originPin, to: targetPin) else { return nil }
        let before = worldMatrix
        setTransformMatrix(placed, relativeTo: nil)
        return before.inverted.map { placed * $0 }
    }

    /// The world matrix, at its scale now, that brings a pin of its own to another.
    fileprivate func placement(bringing pin: GeometricPin, to target: GeometricPin) -> Matrix4x4? {
        guard let position = target.position(relativeTo: nil), let orientation = target.orientation(relativeTo: nil),
              let own = pin.matrix.map({ Transform(matrix: $0) }) else {
            return nil
        }
        let scale = scale(relativeTo: nil)
        let rotation = (orientation * own.rotation.inverse).normalized
        return Transform(scale: scale, rotation: rotation,
                         translation: position - rotation.act(own.translation * scale)).matrix
    }
}

/// An entity's transform within its parent's space, and a pivot: the point and axes, in the entity's own
/// space, that it is placed, turned and scaled about.
///
/// Exported, as every component type is: `EntityStore` keeps components by their type's identity, and Embedded Swift
/// otherwise gives a type one identity in the module that declares it and another everywhere else, so a node's
/// transform set in one module would read back as the default in the other.
@export(interface)
public struct LocalTransform: Hashable, Sendable {

    public var transform: Transform

    /// Nil for none: the entity's origin and axes.
    public var pivot: Matrix4x4?

    public init(transform: Transform = .identity, pivot: Matrix4x4? = nil) {
        self.transform = transform
        self.pivot = pivot
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(transform)
        hasher.combine(pivot)
    }

    /// The transform, then the pivot undone.
    public var matrix: Matrix4x4 {
        let placed = transform.matrix
        guard let pivot, pivot != .identity else { return placed }
        return placed * (pivot.inverted ?? .identity)
    }
}

/// The entity an entity's transform is relative to. Exported, as ``LocalTransform`` is.
@export(interface)
public struct Parent: Hashable, Sendable {

    public var entity: EntityID

    public init(_ entity: EntityID) {
        self.entity = entity
    }
}

/// Whether an entity is drawn, and how opaque, which its descendants inherit. Exported, as ``LocalTransform`` is.
@export(interface)
public struct Visibility: Hashable, Sendable {

    public var isHidden: Bool

    public var opacity: Float

    /// Which lights, cameras and passes the entity takes part in.
    public var categoryBitMask: Int

    public init(isHidden: Bool = false, opacity: Float = 1, categoryBitMask: Int = 1) {
        self.isHidden = isHidden
        self.opacity = opacity
        self.categoryBitMask = categoryBitMask
    }
}

/// A world matrix an entity's transform is relative to in place of its parent's: where it's attached, whatever it's
/// inside. Exported, as ``LocalTransform`` is.
@export(interface)
public struct AttachedSpace: Hashable, Sendable {

    public var matrix: Matrix4x4

    public init(_ matrix: Matrix4x4) {
        self.matrix = matrix
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(matrix)
    }
}

public extension EntityStore {

    /// The entity's transform in world space: each parent's local transform times its own, up the chain.
    /// An entity with no local transform counts as the identity; the chain stops at a parent that is gone, or at an
    /// entity attached to a space of its own.
    func worldMatrix(of entity: EntityID) -> Matrix4x4 {
        var matrix = self[LocalTransform.self, entity]?.matrix ?? .identity
        if let space = self[AttachedSpace.self, entity] { return space.matrix * matrix }
        var current = self[Parent.self, entity]?.entity
        var depth = 0
        while let parent = current, isAlive(parent), depth < 1 << 16 {
            if let local = self[LocalTransform.self, parent] {
                matrix = local.matrix * matrix
            }
            if let space = self[AttachedSpace.self, parent] { return space.matrix * matrix }
            current = self[Parent.self, parent]?.entity
            depth += 1
        }
        return matrix
    }
}

import SceneCore

/// Where an entity's transform puts it, and conversions between entities' spaces, as RealityKit's `HasTransform`.
/// A nil reference entity means the scene's space.
extension Entity {

    /// Its scale, rotation and translation within its parent.
    public var transform: Transform {
        get { store[LocalTransform.self, entityID]?.transform ?? .identity }
        set {
            if store.modify(LocalTransform.self, of: entityID, { $0.transform = newValue }) == nil {
                store[LocalTransform.self, entityID] = LocalTransform(transform: newValue)
            }
        }
    }

    public var position: SIMD3<Float> {
        get { transform.translation }
        set { transform.translation = newValue }
    }

    public var orientation: Quaternion {
        get { transform.rotation }
        set { transform.rotation = newValue }
    }

    public var scale: SIMD3<Float> {
        get { transform.scale }
        set { transform.scale = newValue }
    }

    /// Its transform as a matrix within its parent.
    public var transformMatrix: Matrix4x4 {
        get { transform.matrix }
        set { transform = Transform(matrix: newValue) }
    }

    /// The matrix from its space to the scene's.
    var worldMatrix: Matrix4x4 {
        store.worldMatrix(of: entityID)
    }

    /// The matrix from the reference entity's space to the scene's.
    static func worldMatrix(of entity: Entity?) -> Matrix4x4 {
        entity?.worldMatrix ?? .identity
    }

    /// The matrix from the scene's space to its parent's.
    private var parentInverse: Matrix4x4 {
        parent.map { $0.worldMatrix.inverse ?? .identity } ?? .identity
    }

    // MARK: Relative to another entity

    public func transformMatrix(relativeTo referenceEntity: Entity?) -> Matrix4x4 {
        guard let referenceEntity else { return worldMatrix }
        return (referenceEntity.worldMatrix.inverse ?? .identity) * worldMatrix
    }

    public func setTransformMatrix(_ transform: Matrix4x4, relativeTo referenceEntity: Entity?) {
        let world = Self.worldMatrix(of: referenceEntity) * transform
        self.transform = Transform(matrix: parentInverse * world)
    }

    public func position(relativeTo referenceEntity: Entity?) -> SIMD3<Float> {
        transformMatrix(relativeTo: referenceEntity).translation
    }

    public func setPosition(_ position: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        let world = Self.worldMatrix(of: referenceEntity).transformPoint(position)
        self.position = parentInverse.transformPoint(world)
    }

    public func orientation(relativeTo referenceEntity: Entity?) -> Quaternion {
        Transform(matrix: transformMatrix(relativeTo: referenceEntity)).rotation
    }

    public func setOrientation(_ orientation: Quaternion, relativeTo referenceEntity: Entity?) {
        let reference = referenceEntity.map { $0.orientation(relativeTo: nil) } ?? .identity
        let parentRotation = parent.map { $0.orientation(relativeTo: nil) } ?? .identity
        self.orientation = (parentRotation.inverse * reference * orientation).normalized
    }

    public func scale(relativeTo referenceEntity: Entity?) -> SIMD3<Float> {
        Transform(matrix: transformMatrix(relativeTo: referenceEntity)).scale
    }

    public func setScale(_ scale: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        let reference = referenceEntity.map { $0.scale(relativeTo: nil) } ?? SIMD3(repeating: 1)
        let parentScale = parent.map { $0.scale(relativeTo: nil) } ?? SIMD3(repeating: 1)
        self.scale = reference * scale / parentScale
    }

    /// Moves it straight to a transform relative to another entity. RealityKit's animated form comes with animation.
    public func move(to transform: Transform, relativeTo referenceEntity: Entity?) {
        setTransformMatrix(transform.matrix, relativeTo: referenceEntity)
    }

    public func move(to transform: Matrix4x4, relativeTo referenceEntity: Entity?) {
        setTransformMatrix(transform, relativeTo: referenceEntity)
    }

    // MARK: Conversions

    /// A point in the reference entity's space, in this one's.
    public func convert(position: SIMD3<Float>, from referenceEntity: Entity?) -> SIMD3<Float> {
        (worldMatrix.inverse ?? .identity).transformPoint(Self.worldMatrix(of: referenceEntity).transformPoint(position))
    }

    /// A point in this entity's space, in the reference entity's.
    public func convert(position: SIMD3<Float>, to referenceEntity: Entity?) -> SIMD3<Float> {
        transformMatrix(relativeTo: referenceEntity).transformPoint(position)
    }

    /// A direction in the reference entity's space, in this one's: turned and scaled, not moved.
    public func convert(direction: SIMD3<Float>, from referenceEntity: Entity?) -> SIMD3<Float> {
        (worldMatrix.inverse ?? .identity).transformDirection(Self.worldMatrix(of: referenceEntity).transformDirection(direction))
    }

    public func convert(direction: SIMD3<Float>, to referenceEntity: Entity?) -> SIMD3<Float> {
        transformMatrix(relativeTo: referenceEntity).transformDirection(direction)
    }

    /// A surface normal in the reference entity's space, in this one's: through the inverse transpose, and not
    /// renormalised, as RealityKit leaves it.
    public func convert(normal: SIMD3<Float>, from referenceEntity: Entity?) -> SIMD3<Float> {
        let matrix = (worldMatrix.inverse ?? .identity) * Self.worldMatrix(of: referenceEntity)
        return Self.normalTransform(matrix).transformDirection(normal)
    }

    public func convert(normal: SIMD3<Float>, to referenceEntity: Entity?) -> SIMD3<Float> {
        Self.normalTransform(transformMatrix(relativeTo: referenceEntity)).transformDirection(normal)
    }

    private static func normalTransform(_ matrix: Matrix4x4) -> Matrix4x4 {
        (matrix.inverse ?? .identity).transpose
    }

    /// A transform in the reference entity's space, in this one's.
    public func convert(transform: Transform, from referenceEntity: Entity?) -> Transform {
        Transform(matrix: (worldMatrix.inverse ?? .identity) * Self.worldMatrix(of: referenceEntity) * transform.matrix)
    }

    public func convert(transform: Transform, to referenceEntity: Entity?) -> Transform {
        Transform(matrix: transformMatrix(relativeTo: referenceEntity) * transform.matrix)
    }

    // MARK: Aiming

    /// Places it at a position and turns its -z axis toward a target, both in the reference entity's space, keeping its
    /// scale.
    public func look(at target: SIMD3<Float>, from position: SIMD3<Float>, upVector: SIMD3<Float> = SIMD3(0, 1, 0),
                     relativeTo referenceEntity: Entity?) {
        let view = Matrix4x4.lookAt(eye: position, target: target, up: upVector)
        let placed = view.inverse ?? Matrix4x4(translation: position)
        let world = Self.worldMatrix(of: referenceEntity) * placed
        let kept = scale
        var local = Transform(matrix: parentInverse * world)
        local.scale = kept
        transform = local
    }

    // MARK: Bounds

    /// The bounds of what it draws, and with `recursive` what its descendants draw, in the reference entity's space.
    public func visualBounds(recursive: Bool = true, relativeTo referenceEntity: Entity?,
                             excludeInactive: Bool = false) -> BoundingBox {
        let toReference = (Self.worldMatrix(of: referenceEntity).inverse ?? .identity)
        var bounds = BoundingBox.empty
        func add(_ entity: Entity) {
            if excludeInactive, !entity.isEnabledInHierarchy { return }
            if let model = entity.components[ModelComponent.self] {
                bounds.formUnion(model.mesh.bounds.transformed(by: toReference * entity.worldMatrix))
            }
            if recursive { entity.childList.forEach(add) }
        }
        add(self)
        return bounds
    }
}

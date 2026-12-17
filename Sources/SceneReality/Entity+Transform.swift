import SceneCore

/// Where an entity's transform puts it, and conversions between entities' spaces, as RealityKit's `HasTransform`.
/// A nil reference entity means the scene's space.
extension Entity {

    /// Its scale, rotation and translation within its parent.
    public var transform: Transform {
        get { store[LocalTransform.self, entityID]?.transform ?? .identity }
        set {
            ImplicitChanges.recording?.willChange(Transform.self, of: self)
            if store.modify(LocalTransform.self, of: entityID, { $0.transform = newValue }) == nil {
                store[LocalTransform.self, entityID] = LocalTransform(transform: newValue)
            }
            transformDidChange()
        }
    }

    private func transformDidChange() {
        observation?.didChange(\.transform)
        guard let scene, scene.hasSubscribers(to: ComponentEvents.DidChange.self) else { return }
        scene.post(ComponentEvents.DidChange(entity: self, componentType: Transform.self))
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

    /// The matrix from the scene's space to the one its transform is in: its parent's, unless it's attached.
    private var parentInverse: Matrix4x4 {
        if let attachedSpace { return attachedSpace.inverted ?? .identity }
        return parent.map { $0.worldMatrix.inverted ?? .identity } ?? .identity
    }

    /// The space of the pin it's attached to, which its transform is relative to in place of its parent's.
    var attachedSpace: Matrix4x4? {
        get { store[AttachedSpace.self, entityID]?.matrix }
        set { store[AttachedSpace.self, entityID] = newValue.map(AttachedSpace.init) }
    }

    // MARK: Relative to another entity

    public func transformMatrix(relativeTo referenceEntity: Entity?) -> Matrix4x4 {
        guard let referenceEntity else { return worldMatrix }
        return (referenceEntity.worldMatrix.inverted ?? .identity) * worldMatrix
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

    /// Turns it to an orientation relative to another entity. Between scales that aren't even it's the axes that are
    /// turned that way, and then scaled; its own scale stays as it is.
    public func setOrientation(_ orientation: Quaternion, relativeTo referenceEntity: Entity?) {
        let isReflected = scale(relativeTo: referenceEntity).x < 0
        let turned = Transform(scale: SIMD3(repeating: isReflected ? -1 : 1), rotation: orientation)
        self.orientation = local(turned, relativeTo: referenceEntity).rotation
    }

    /// What a transform relative to another entity is to its parent.
    private func local(_ transform: Transform, relativeTo referenceEntity: Entity?) -> Transform {
        Transform(matrix: parentInverse * (Self.worldMatrix(of: referenceEntity) * transform.matrix))
    }

    public func scale(relativeTo referenceEntity: Entity?) -> SIMD3<Float> {
        Transform(matrix: transformMatrix(relativeTo: referenceEntity)).scale
    }

    /// Scales it by a scale along another entity's axes, as it'd be on its parent's; its own orientation stays as it is
    /// and, as in RealityKit, isn't reckoned with, so between scales that aren't even it may not read back the same.
    public func setScale(_ scale: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        self.scale = local(Transform(scale: scale), relativeTo: referenceEntity).scale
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
        (worldMatrix.inverted ?? .identity).transformPoint(Self.worldMatrix(of: referenceEntity).transformPoint(position))
    }

    /// A point in this entity's space, in the reference entity's.
    public func convert(position: SIMD3<Float>, to referenceEntity: Entity?) -> SIMD3<Float> {
        transformMatrix(relativeTo: referenceEntity).transformPoint(position)
    }

    /// A direction in the reference entity's space, in this one's: turned and scaled, not moved.
    public func convert(direction: SIMD3<Float>, from referenceEntity: Entity?) -> SIMD3<Float> {
        (worldMatrix.inverted ?? .identity).transformDirection(Self.worldMatrix(of: referenceEntity).transformDirection(direction))
    }

    public func convert(direction: SIMD3<Float>, to referenceEntity: Entity?) -> SIMD3<Float> {
        transformMatrix(relativeTo: referenceEntity).transformDirection(direction)
    }

    /// A surface normal in the reference entity's space, in this one's: through the inverse transpose, and not
    /// renormalised, as RealityKit leaves it.
    public func convert(normal: SIMD3<Float>, from referenceEntity: Entity?) -> SIMD3<Float> {
        let matrix = (worldMatrix.inverted ?? .identity) * Self.worldMatrix(of: referenceEntity)
        return Self.normalTransform(matrix).transformDirection(normal)
    }

    public func convert(normal: SIMD3<Float>, to referenceEntity: Entity?) -> SIMD3<Float> {
        Self.normalTransform(transformMatrix(relativeTo: referenceEntity)).transformDirection(normal)
    }

    private static func normalTransform(_ matrix: Matrix4x4) -> Matrix4x4 {
        (matrix.inverted ?? .identity).transpose
    }

    /// A transform in the reference entity's space, in this one's.
    public func convert(transform: Transform, from referenceEntity: Entity?) -> Transform {
        Transform(matrix: (worldMatrix.inverted ?? .identity) * Self.worldMatrix(of: referenceEntity) * transform.matrix)
    }

    public func convert(transform: Transform, to referenceEntity: Entity?) -> Transform {
        Transform(matrix: transformMatrix(relativeTo: referenceEntity) * transform.matrix)
    }

    // MARK: Aiming

    /// Places it at a position and turns its -z axis toward a target, both in the reference entity's space, keeping its
    /// scale.
    public func look(at target: SIMD3<Float>, from position: SIMD3<Float>, upVector: SIMD3<Float> = SIMD3(0, 1, 0),
                     relativeTo referenceEntity: Entity?) {
        look(at: target, from: position, upVector: upVector, relativeTo: referenceEntity, forward: .negativeZ)
    }

    /// Which way an entity faces.
    public enum ForwardDirection: Hashable, Sendable {
        /// As cameras and lights do.
        case negativeZ
        /// As characters and USD models do.
        case positiveZ
    }

    /// Places the entity and turns its forward direction to the target, keeping its scale.
    public func look(at target: SIMD3<Float>, from position: SIMD3<Float>, upVector: SIMD3<Float> = SIMD3(0, 1, 0),
                     relativeTo referenceEntity: Entity?, forward: ForwardDirection = .negativeZ) {
        // Looking along +z at the target is looking along -z at the point as far behind.
        let seen = forward == .negativeZ ? target : position * 2 - target
        let view = Matrix4x4.lookAt(eye: position, target: seen, up: upVector)
        let placed = view.inverted ?? Matrix4x4(translation: position)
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
        let toReference = (Self.worldMatrix(of: referenceEntity).inverted ?? .identity)
        var bounds = BoundingBox.empty
        func add(_ entity: Entity) {
            if excludeInactive, !entity.isEnabledInHierarchy { return }
            if let model = entity.components[ModelComponent.self] {
                let own = entity.components[MeshInstancesComponent.self]?.bounds(of: model.mesh.bounds) ?? model.mesh.bounds
                bounds.formUnion(own.transformed(by: toReference * entity.worldMatrix))
            }
            if let splats = entity.components[GaussianSplatComponent.self]?.splatResource {
                splats.refresh()
                if !splats.bounds.isEmpty { bounds.formUnion(splats.bounds.transformed(by: toReference * entity.worldMatrix)) }
            }
            if recursive { entity.childList.forEach(add) }
        }
        add(self)
        return bounds
    }
}

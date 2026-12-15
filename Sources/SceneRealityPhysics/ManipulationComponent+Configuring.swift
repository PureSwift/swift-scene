import SceneCore
public import SceneReality

extension ManipulationComponent {

    /// Gives an entity all it takes to be picked up: a `ManipulationComponent`, an `InputTargetComponent`, a hover effect,
    /// and a collision shape: a box around it and what's below it, without others given.
    @MainActor
    public static func configureEntity(_ entity: Entity, hoverEffect: HoverEffectComponent.HoverEffect? = nil,
                                       allowedInputTypes: InputTargetComponent.InputType? = nil, collisionShapes: [ShapeResource]? = nil) {
        if !entity.components.has(ManipulationComponent.self) { entity.components.set(ManipulationComponent()) }
        entity.components.set(InputTargetComponent(allowedInputTypes: allowedInputTypes ?? .all))
        entity.components.set(hoverEffect.map { HoverEffectComponent($0) } ?? HoverEffectComponent())
        if let collisionShapes {
            entity.components.set(CollisionComponent(shapes: collisionShapes))
        } else if !entity.components.has(CollisionComponent.self) {
            let bounds = entity.visualBounds(recursive: true, relativeTo: entity)
            if !bounds.isEmpty {
                entity.components.set(CollisionComponent(shapes: [.generateBox(size: bounds.extents).offsetBy(translation: bounds.center)]))
            }
        }
    }
}

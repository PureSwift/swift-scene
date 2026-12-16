#if canImport(SwiftUI) && !os(watchOS)
import SceneCore
@_spi(SceneRealityEngine) import SceneReality
import SwiftUI

/// An entity that's been picked up, by its `ManipulationComponent`.
@MainActor
struct Manipulation {
    let entity: Entity
    /// Where it was, in its parent's space.
    let start: Transform
    /// The plane it's dragged along, in the scene, and where on it it's held.
    let plane: Matrix4x4
    let grip: SIMD3<Float>
    /// Where it was when the gesture that's moving it now began.
    var base: Transform
    /// Which gestures are at it.
    var gestures: Set<Kind> = []

    enum Kind { case drag, turn, size }

    static let devices: ManipulationEvents.InputDeviceSet = [.pointer]
}

extension RealityViewModel {

    /// What picking up the entity under the pointer picks up: the nearest at or above it with a `ManipulationComponent`,
    /// or what a `HitTarget` says.
    var manipulable: Entity? {
        var next = entity
        while let entity = next {
            if let target = entity.components[ManipulationComponent.HitTarget.self]?.redirectedEntity {
                return target.components.has(ManipulationComponent.self) ? target : nil
            }
            if entity.components.has(ManipulationComponent.self) { return entity }
            next = entity.parent
        }
        return nil
    }

    /// Picks up what's under the pointer, for a gesture at a point of the view's in SwiftUI's space.
    private func pickUp(_ kind: Manipulation.Kind, at point: CGPoint) {
        if var held = manipulation {
            // A gesture that joins in goes on from where the others have it.
            if held.gestures.insert(kind).inserted { held.base = held.entity.transform }
            manipulation = held
            return
        }
        guard let entity = manipulable else { return }
        // Its y axis is along the camera's z.
        var plane = view.cameraTransform
        plane.rotation = plane.rotation * Quaternion(angle: .pi / 2, around: SIMD3(1, 0, 0))
        plane.translation = entity.position(relativeTo: nil)
        let place = viewPoint(point)
        if let hit = view.hitTest(place, query: .nearest).first { plane.translation = hit.position }
        let grip = view.unproject(place, ontoPlane: plane.matrix) ?? plane.translation
        manipulation = Manipulation(entity: entity, start: entity.transform, plane: plane.matrix, grip: grip, base: entity.transform, gestures: [kind])
        entity.scene?.post(ManipulationEvents.WillBegin(entity: entity, inputDeviceSet: Manipulation.devices, pivot: entity.convert(position: grip, from: nil)))
    }

    private func moved(_ change: (inout Manipulation, ManipulationComponent.Dynamics) -> Void) {
        guard var manipulation, let component = manipulation.entity.components[ManipulationComponent.self] else { return }
        change(&manipulation, component.dynamics)
        self.manipulation = manipulation
        let entity = manipulation.entity
        entity.scene?.post(ManipulationEvents.DidUpdateTransform(
            entity: entity, inputDeviceSet: Manipulation.devices, pivot: entity.convert(position: manipulation.grip, from: nil)))
    }

    func manipulate(dragging point: CGPoint, from start: CGPoint) {
        pickUp(.drag, at: start)
        moved { manipulation, dynamics in
            guard dynamics.translationBehavior.isAllowed, let place = view.unproject(viewPoint(point), ontoPlane: manipulation.plane) else { return }
            let entity = manipulation.entity
            let held = entity.parent.map { $0.convert(position: manipulation.base.translation, to: nil) } ?? manipulation.base.translation
            entity.setPosition(held + place - manipulation.grip, relativeTo: nil)
        }
    }

    /// Turns it about the way it's seen.
    func manipulate(turning angle: Angle, at point: CGPoint) {
        pickUp(.turn, at: point)
        moved { manipulation, dynamics in
            guard dynamics.primaryRotationBehavior.isAllowed else { return }
            let entity = manipulation.entity, toScene = entity.parent?.orientation(relativeTo: nil) ?? .identity
            // SwiftUI's angles are clockwise, and one about an axis toward who's looking isn't.
            let turn = Quaternion(angle: -Float(angle.radians), around: view.cameraTransform.rotation.act(SIMD3(0, 0, 1)))
            entity.setOrientation((turn * toScene * manipulation.base.rotation).normalized, relativeTo: nil)
        }
    }

    func manipulate(scaling scale: CGFloat, at point: CGPoint) {
        pickUp(.size, at: point)
        moved { manipulation, dynamics in
            guard dynamics.scalingBehavior.isAllowed, scale > 0 else { return }
            manipulation.entity.scale = manipulation.base.scale * Float(scale)
        }
    }

    /// Lets go, once every gesture has.
    func endManipulation(_ kind: Manipulation.Kind, wasCancelled: Bool) {
        guard var ended = manipulation, ended.gestures.remove(kind) != nil else { return }
        manipulation = ended
        guard ended.gestures.isEmpty else { return }
        manipulation = nil
        let entity = ended.entity, scene = entity.scene
        scene?.post(ManipulationEvents.WillRelease(entity: entity, inputDeviceSet: Manipulation.devices, wasCancelled: wasCancelled))
        guard wasCancelled || entity.components[ManipulationComponent.self]?.releaseBehavior == .reset, scene != nil else {
            scene?.post(ManipulationEvents.WillEnd(entity: entity))
            return
        }
        // Back to where it was, over a moment.
        let controller = entity.move(to: ended.start, relativeTo: entity.parent, duration: 0.25)
        manipulationReturn = scene?.subscribe(to: AnimationEvents.PlaybackCompleted.self, on: entity) { [weak self, weak scene] event in
            guard event.playbackController === controller else { return }
            self?.manipulationReturn = nil
            scene?.post(ManipulationEvents.WillEnd(entity: entity))
        }
    }
}

#if !os(tvOS)
/// Picks up and moves entities with a `ManipulationComponent`.
struct ManipulationGesture: Gesture {
    let model: RealityViewModel
    /// True while each goes on, so that one that's cancelled, which isn't told of its end, lets go too.
    @GestureState private var isDragging = false

    var body: some Gesture {
        let canHold = model.manipulable != nil || model.manipulation != nil
        return DragGesture(minimumDistance: 1)
            .onChanged { model.manipulate(dragging: $0.location, from: $0.startLocation) }
            .onEnded { _ in model.endManipulation(.drag, wasCancelled: false) }
            .simultaneously(with: turnAndSize)
            .map { _ in }
            .updating($isDragging) { _, isDragging, _ in isDragging = canHold }
    }

    private var turnAndSize: some Gesture {
        RotateGesture()
            .onChanged { model.manipulate(turning: $0.rotation, at: $0.startLocation) }
            .onEnded { _ in model.endManipulation(.turn, wasCancelled: false) }
            .simultaneously(with: MagnifyGesture()
                .onChanged { model.manipulate(scaling: $0.magnification, at: $0.startLocation) }
                .onEnded { _ in model.endManipulation(.size, wasCancelled: false) })
    }
}
#endif
#endif

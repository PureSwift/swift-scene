#if canImport(UIKit) && os(iOS)
import Foundation
import SceneCore
public import SceneReality
public import UIKit

/// A gesture on an entity in an `ARView`, as RealityKit's `EntityGestureRecognizer`.
@MainActor
public protocol EntityGestureRecognizer: UIGestureRecognizer {
    var entity: (any HasCollision)? { get set }

    /// Where the touch meets what it's on, in an entity's space, or the scene's; nil where it meets nothing.
    func location(in entity: Entity?) -> SIMD3<Float>?
}

public extension EntityGestureRecognizer {
    func location(in entity: Entity?) -> SIMD3<Float>? {
        guard let view = view as? ARView else { return nil }
        let hit = view.hitTest(location(in: view), query: .nearest).first?.position
        return hit.map { entity?.convert(position: $0, from: nil) ?? $0 }
    }
}

extension EntityGestureRecognizer {

    /// Whether a touch is on the recognizer's entity, or one below it.
    fileprivate func isOnEntity(_ touches: Set<UITouch>) -> Bool {
        guard let view = view as? ARView, let entity else { return false }
        return touches.contains { touch in
            var next = view.entity(at: touch.location(in: view))
            while let hit = next {
                if hit === entity { return true }
                next = hit.parent
            }
            return false
        }
    }
}

/// Drags an entity over the level plane it's on, as RealityKit's `EntityTranslationGestureRecognizer`.
open class EntityTranslationGestureRecognizer: UIGestureRecognizer, EntityGestureRecognizer {

    public weak var entity: (any HasCollision)?

    /// Where the touch began and is, in the scene.
    private var start: SIMD3<Float>?
    private var current: SIMD3<Float>?
    /// What's been taken off the translation by setting it, in the scene.
    private var offset = SIMD3<Float>(0, 0, 0)
    /// Where the entity was held.
    private var held = SIMD3<Float>(0, 0, 0)
    private var time: TimeInterval = 0
    private var speed = SIMD3<Float>(0, 0, 0)

    public override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
    }

    /// Where a touch falls on the plane.
    private func place(of touches: Set<UITouch>) -> SIMD3<Float>? {
        guard let view = view as? ARView, let entity, let touch = touches.first else { return nil }
        var plane = Transform()
        plane.translation = start ?? entity.position(relativeTo: nil)
        return view.unproject(touch.location(in: view), ontoPlane: plane.matrix)
    }

    open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard start == nil, numberOfTouches <= 1, isOnEntity(touches), let entity, let place = place(of: touches) else {
            if state == .possible { state = .failed }
            return
        }
        start = place
        current = place
        held = entity.position(relativeTo: nil)
        time = event.timestamp
    }

    open override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let start, let current, let place = place(of: touches) else { return }
        speed = (place - current) / Float(max(event.timestamp - time, 1e-3))
        time = event.timestamp
        self.current = place
        entity?.setPosition(held + place - start, relativeTo: nil)
        state = state == .possible ? .began : .changed
    }

    open override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = state == .possible ? .failed : .ended
    }

    open override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .cancelled
    }

    open override func reset() {
        super.reset()
        start = nil
        current = nil
        offset = SIMD3(0, 0, 0)
        speed = SIMD3(0, 0, 0)
    }

    open override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        !(preventedGestureRecognizer is any EntityGestureRecognizer) && super.canPrevent(preventedGestureRecognizer)
    }

    /// How far it's been dragged, along an entity's axes, or the scene's; nil before it's begun.
    open func translation(in entity: Entity?) -> SIMD3<Float>? {
        guard let start, let current else { return nil }
        let moved = current - start - offset
        return entity?.convert(direction: moved, from: nil) ?? moved
    }

    open func setTranslation(_ translation: SIMD3<Float>, in entity: Entity?) {
        guard let start, let current else { return }
        offset = current - start - (entity?.convert(direction: translation, to: nil) ?? translation)
    }

    /// In metres a second.
    open func velocity(in entity: Entity?) -> SIMD3<Float> { entity?.convert(direction: speed, from: nil) ?? speed }

    /// Where the touch is on the plane.
    public func location(in entity: Entity?) -> SIMD3<Float>? { current.map { entity?.convert(position: $0, from: nil) ?? $0 } }
}

/// Turns an entity about its own upward axis, as RealityKit's `EntityRotationGestureRecognizer`.
open class EntityRotationGestureRecognizer: UIRotationGestureRecognizer, EntityGestureRecognizer {

    public weak var entity: (any HasCollision)?
    private var last: CGFloat = 0

    public override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        addTarget(self, action: #selector(turn))
    }

    @objc private func turn() {
        if state == .began { last = 0 }
        guard state == .began || state == .changed, let entity else { return }
        // A turn's clockwise as it's seen, and the other way about an axis that points at who's looking.
        entity.orientation = (entity.orientation * Quaternion(angle: -Float(rotation - last), axis: SIMD3(0, 1, 0))).normalized
        last = rotation
    }

    open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if numberOfTouches <= 1, !isOnEntity(touches), state == .possible { state = .failed }
    }

    open override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        !(preventedGestureRecognizer is any EntityGestureRecognizer) && super.canPrevent(preventedGestureRecognizer)
    }
}

/// Scales an entity, as RealityKit's `EntityScaleGestureRecognizer`.
open class EntityScaleGestureRecognizer: UIPinchGestureRecognizer, EntityGestureRecognizer {

    public weak var entity: (any HasCollision)?
    private var last: CGFloat = 1

    public override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        addTarget(self, action: #selector(resize))
    }

    @objc private func resize() {
        if state == .began { last = 1 }
        guard state == .began || state == .changed, let entity, scale > 0 else { return }
        entity.scale *= Float(scale / last)
        last = scale
    }

    open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if numberOfTouches <= 1, !isOnEntity(touches), state == .possible { state = .failed }
    }

    open override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        !(preventedGestureRecognizer is any EntityGestureRecognizer) && super.canPrevent(preventedGestureRecognizer)
    }
}

extension ARView {

    /// Which gestures move an entity.
    public struct EntityGestures: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let translation = EntityGestures(rawValue: 1 << 0)
        public static let rotation = EntityGestures(rawValue: 1 << 1)
        public static let scale = EntityGestures(rawValue: 1 << 2)
        public static let all: EntityGestures = [.translation, .rotation, .scale]
    }

    /// Has gestures on an entity with a collision shape move it. Returns what it adds to the view.
    @discardableResult
    public func installGestures(_ gestures: EntityGestures = .all, for entity: any HasCollision) -> [any EntityGestureRecognizer] {
        var made: [any EntityGestureRecognizer] = []
        if gestures.contains(.translation) { made.append(EntityTranslationGestureRecognizer(target: nil, action: nil)) }
        if gestures.contains(.rotation) { made.append(EntityRotationGestureRecognizer(target: nil, action: nil)) }
        if gestures.contains(.scale) { made.append(EntityScaleGestureRecognizer(target: nil, action: nil)) }
        for recognizer in made {
            recognizer.entity = entity
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
        return made
    }
}

extension ARView: UIGestureRecognizerDelegate {

    /// An entity's gestures go together: it can be turned and scaled as it's dragged.
    @objc open dynamic func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                              shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let one = gestureRecognizer as? any EntityGestureRecognizer, let other = otherGestureRecognizer as? any EntityGestureRecognizer else {
            return false
        }
        return one.entity === other.entity
    }

    @objc open dynamic func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { true }
}
#endif

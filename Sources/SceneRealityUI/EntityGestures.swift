#if canImport(SwiftUI) && !os(watchOS)
import Observation
import SceneCore
@_spi(SceneRealityEngine) public import SceneReality
public import SceneRealityPhysics
public import SwiftUI

/// Changes points between SwiftUI's spaces and entities', as RealityKit's `RealityCoordinateSpaceProjecting`.
@MainActor
public protocol RealityCoordinateSpaceProjecting {
    /// Where a point in the scene is seen.
    func project(point: SIMD3<Float>, to space: some CoordinateSpaceProtocol) -> CGPoint?
    /// Where a point falls on a plane, whose transform's y axis is normal to it.
    func unproject(_ point: CGPoint, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace,
                   ontoPlane planeTransform: Matrix4x4) -> SIMD3<Float>?
    func ray(through point: CGPoint, in space: some CoordinateSpaceProtocol,
             to realitySpace: some RealityCoordinateSpace) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)?
    func entity(at point: CGPoint, in space: some CoordinateSpaceProtocol) -> Entity?
    func entities(at point: CGPoint, in space: some CoordinateSpaceProtocol) -> [Entity]
    func hitTest(point: CGPoint, in space: some CoordinateSpaceProtocol, query: CollisionCastQueryType,
                 mask: CollisionGroup) -> [CollisionCastHit]
}

extension RealityViewModel {

    func project(_ point: SIMD3<Float>, to space: some CoordinateSpaceProtocol) -> CGPoint? {
        guard let geometry, let place = view.project(point) else { return nil }
        // Turned back as it's turned over.
        let own = viewPoint(place), origin = geometry.frame(in: space).origin
        return CGPoint(x: own.x + origin.x, y: own.y + origin.y)
    }

    func ray(_ point: CGPoint, in space: some CoordinateSpaceProtocol,
             to realitySpace: some RealityCoordinateSpace) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard let ray = view.ray(through: viewPoint(point, in: space)) else { return nil }
        let origin = realitySpace.convert(ray.origin, from: SceneRealityCoordinateSpace())
        return (origin, (realitySpace.convert(ray.origin + ray.direction, from: SceneRealityCoordinateSpace()) - origin).normalized)
    }

    func unproject(_ point: CGPoint, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace,
                   onto plane: Matrix4x4) -> SIMD3<Float>? {
        view.unproject(viewPoint(point, in: space), ontoPlane: plane).map { realitySpace.convert($0, from: SceneRealityCoordinateSpace()) }
    }
}

extension RealityViewCameraContent: RealityCoordinateSpaceProjecting {

    public func project(point: SIMD3<Float>, to space: some CoordinateSpaceProtocol) -> CGPoint? { model.project(point, to: space) }

    public func unproject(_ point: CGPoint, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace,
                          ontoPlane: Matrix4x4) -> SIMD3<Float>? {
        model.unproject(point, from: space, to: realitySpace, onto: ontoPlane)
    }

    public func ray(through: CGPoint, in space: some CoordinateSpaceProtocol,
                    to realitySpace: some RealityCoordinateSpace) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        model.ray(through, in: space, to: realitySpace)
    }

    public func entity(at point: CGPoint, in space: some CoordinateSpaceProtocol) -> Entity? {
        model.view.entity(at: model.viewPoint(point, in: space))
    }

    public func entities(at point: CGPoint, in space: some CoordinateSpaceProtocol) -> [Entity] {
        model.view.entities(at: model.viewPoint(point, in: space))
    }

    public func hitTest(point: CGPoint, in space: some CoordinateSpaceProtocol, query: CollisionCastQueryType = .all,
                        mask: CollisionGroup = .all) -> [CollisionCastHit] {
        model.view.hitTest(model.viewPoint(point, in: space), query: query, mask: mask)
    }
}

/// A gesture's value, and the entity it's on, as RealityKit's `EntityTargetValue`.
@dynamicMemberLookup
@MainActor
public struct EntityTargetValue<Value> {
    public var gestureValue: Value
    public var entity: Entity
    let model: RealityViewModel

    public subscript<T>(dynamicMember keyPath: KeyPath<Value, T>) -> T { gestureValue[keyPath: keyPath] }
}

extension EntityTargetValue: @MainActor Equatable where Value: Equatable {
    public static func == (lhs: EntityTargetValue<Value>, rhs: EntityTargetValue<Value>) -> Bool {
        lhs.gestureValue == rhs.gestureValue && lhs.entity === rhs.entity
    }
}

extension EntityTargetValue: RealityCoordinateSpaceProjecting {

    private var content: RealityViewCameraContent { RealityViewCameraContent(model: model) }

    public func project(point: SIMD3<Float>, to space: some CoordinateSpaceProtocol) -> CGPoint? { content.project(point: point, to: space) }

    public func unproject(_ point: CGPoint, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace,
                          ontoPlane: Matrix4x4) -> SIMD3<Float>? {
        content.unproject(point, from: space, to: realitySpace, ontoPlane: ontoPlane)
    }

    /// Where a point falls on the plane through the entity that faces the camera, to drag it along.
    public func unproject(_ point: CGPoint, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> SIMD3<Float>? {
        var plane = model.view.cameraTransform
        // Its y axis is along the camera's z.
        plane.rotation = plane.rotation * Quaternion(angle: .pi / 2, around: SIMD3(1, 0, 0))
        plane.translation = entity.position(relativeTo: nil)
        return content.unproject(point, from: space, to: realitySpace, ontoPlane: plane.matrix)
    }

    /// The same for one of the gesture's own points, in the view's space.
    public func unproject(_ keyPath: KeyPath<Value, CGPoint>, to realitySpace: some RealityCoordinateSpace) -> SIMD3<Float>? {
        unproject(gestureValue[keyPath: keyPath], from: .local, to: realitySpace)
    }

    public func ray(through: CGPoint, in space: some CoordinateSpaceProtocol,
                    to realitySpace: some RealityCoordinateSpace) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        content.ray(through: through, in: space, to: realitySpace)
    }

    public func entity(at point: CGPoint, in space: some CoordinateSpaceProtocol) -> Entity? { content.entity(at: point, in: space) }

    public func entities(at point: CGPoint, in space: some CoordinateSpaceProtocol) -> [Entity] { content.entities(at: point, in: space) }

    public func hitTest(point: CGPoint, in space: some CoordinateSpaceProtocol, query: CollisionCastQueryType = .all,
                        mask: CollisionGroup = .all) -> [CollisionCastHit] {
        content.hitTest(point: point, in: space, query: query, mask: mask)
    }
}

/// What the pointer's over, in whichever `RealityView` it's in.
@MainActor
@Observable
final class EntityPointer {
    static let shared = EntityPointer()

    private(set) var entity: Entity?
    @ObservationIgnored private(set) var model: RealityViewModel?

    func moved(_ model: RealityViewModel?, over entity: Entity?) {
        self.model = model
        if entity !== self.entity { self.entity = entity }
    }
}

/// A gesture that begins on some entities: those with an `InputTargetComponent` and a collision shape.
struct EntityGesture<Base: Gesture>: Gesture {
    let base: Base
    let matches: (Entity) -> Bool

    var body: some Gesture<EntityTargetValue<Base.Value>> {
        let pointer = EntityPointer.shared
        let found = pointer.entity.flatMap { matches($0) ? $0 : nil }
        let model = pointer.model
        let gesture = found.flatMap { entity in
            model.map { model in base.map { EntityTargetValue(gestureValue: $0, entity: entity, model: model) } }
        }
        return gesture
    }
}

public extension Gesture {

    /// The gesture where it begins on any entity that takes input.
    func targetedToAnyEntity() -> some Gesture<EntityTargetValue<Value>> {
        EntityGesture(base: self) { _ in true }
    }

    /// The gesture where it begins on an entity, or one below it.
    func targetedToEntity(_ entity: Entity) -> some Gesture<EntityTargetValue<Value>> {
        EntityGesture(base: self) { hit in
            var next: Entity? = hit
            while let now = next {
                if now === entity { return true }
                next = now.parent
            }
            return false
        }
    }

    /// The gesture where it begins on an entity that a query's for.
    func targetedToEntity(where query: QueryPredicate<Entity>) -> some Gesture<EntityTargetValue<Value>> {
        EntityGesture(base: self) { EntityQuery(where: query).selects($0) }
    }
}

/// A gesture of an entity's own, as RealityKit's `GestureComponent`: whichever `RealityView` it's in hears it.
public struct GestureComponent: Component {
    let gesture: AnyGesture<Void>

    @MainActor
    public init(_ gesture: some Gesture) {
        self.gesture = AnyGesture(gesture.map { _ in })
    }
}

// MARK: - Object capture

/// What an `ObjectCaptureSession`'s camera sees: a note that the hardware isn't available.
public struct ObjectCaptureView<Overlay: View>: View {
    private nonisolated(unsafe) let overlay: Overlay

    public nonisolated init(session: ObjectCaptureSession, @ViewBuilder cameraFeedOverlay: () -> Overlay) {
        overlay = cameraFeedOverlay()
    }

    public nonisolated init(session: ObjectCaptureSession) where Overlay == EmptyView {
        overlay = EmptyView()
    }

    public func hideObjectReticle(_ value: Bool = true) -> ObjectCaptureView<Overlay> { self }

    public var body: some View {
        ZStack {
            UnavailableHardware()
            overlay
        }
    }
}

/// What an `ObjectCaptureSession` has seen so far: a note that the hardware isn't available.
public struct ObjectCapturePointCloudView: View {

    public init(session: ObjectCaptureSession) {}

    public func showShotLocations(_ value: Bool = true) -> ObjectCapturePointCloudView { self }

    public var body: some View { UnavailableHardware() }
}

private struct UnavailableHardware: View {
    var body: some View {
        ContentUnavailableView("Hardware not available", systemImage: "camera.metering.unknown",
                               description: Text("This device can't capture objects."))
    }
}
#endif

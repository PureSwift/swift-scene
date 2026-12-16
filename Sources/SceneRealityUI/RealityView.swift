#if canImport(SwiftUI) && !os(watchOS)
import Foundation
import Observation
import SceneCore
@_spi(SceneRealityEngine) @_exported public import SceneReality
@_exported public import SceneRealityPhysics
public import SwiftUI

/// Shows entities among SwiftUI's views, as RealityKit's `RealityView`.
///
/// `make` runs once, to load and add entities; `update` after it, and whenever the state it reads changes. They're seen
/// from 2 m back along +z, or from a camera entity if there's one, over whatever's behind the view.
public struct RealityView<Content: View>: View {
    private let content: @MainActor @Sendable () -> Content

    public typealias DefaultPlaceholder = RealityViewDefaultPlaceholder

    public var body: some View { content() }

    #if os(visionOS)
    public nonisolated init<P: View>(make: @escaping @MainActor @Sendable (inout RealityViewContent) async -> Void,
                                     update: (@MainActor (inout RealityViewContent) -> Void)? = nil,
                                     @ViewBuilder placeholder: () -> P) where Content == RealityViewContent.Body<P> {
        nonisolated(unsafe) let update = update
        nonisolated(unsafe) let placeholder = placeholder()
        content = { RealityViewContent.Body(make: make, update: update, placeholder: placeholder) }
    }

    public nonisolated init(make: @escaping @MainActor @Sendable (inout RealityViewContent) async -> Void,
                            update: (@MainActor (inout RealityViewContent) -> Void)? = nil)
    where Content == RealityViewContent.Body<RealityViewDefaultPlaceholder> {
        nonisolated(unsafe) let update = update
        content = { RealityViewContent.Body(make: make, update: update, placeholder: RealityViewDefaultPlaceholder()) }
    }
    #else
    public nonisolated init<P: View>(make: @escaping @MainActor @Sendable (inout RealityViewCameraContent) async -> Void,
                                     update: (@MainActor (inout RealityViewCameraContent) -> Void)? = nil,
                                     @ViewBuilder placeholder: () -> P) where Content == RealityViewCameraContent.Body<P> {
        nonisolated(unsafe) let update = update
        nonisolated(unsafe) let placeholder = placeholder()
        content = { RealityViewCameraContent.Body(make: make, update: update, placeholder: placeholder) }
    }

    public nonisolated init(make: @escaping @MainActor @Sendable (inout RealityViewCameraContent) async -> Void,
                            update: (@MainActor (inout RealityViewCameraContent) -> Void)? = nil)
    where Content == RealityViewCameraContent.Body<RealityViewDefaultPlaceholder> {
        nonisolated(unsafe) let update = update
        content = { RealityViewCameraContent.Body(make: make, update: update, placeholder: RealityViewDefaultPlaceholder()) }
    }
    #endif

    /// With views to show among the entities. It's seen as on Apple Vision Pro, not through a camera: what's at the
    /// scene's origin is in the view's middle, at 1360 points a metre.
    public nonisolated init<A: AttachmentContent, P: View>(
        make: @escaping @MainActor @Sendable (inout RealityViewContent, RealityViewAttachments) async -> Void,
        update: (@MainActor (inout RealityViewContent, RealityViewAttachments) -> Void)? = nil,
        @ViewBuilder placeholder: () -> P, @AttachmentContentBuilder attachments: @escaping () -> A
    ) where Content == RealityViewAttachmentBuilderContent<A, RealityViewContent.Body<P>> {
        nonisolated(unsafe) let update = update
        nonisolated(unsafe) let placeholder = placeholder()
        nonisolated(unsafe) let attachments = attachments
        content = { RealityViewAttachmentBuilderContent { holder in
            RealityViewContent.Body(make: { content in
                holder.update(attachments(), in: content.model)
                await make(&content, holder.attachments)
            }, update: { content in
                holder.update(attachments(), in: content.model)
                update?(&content, holder.attachments)
            }, placeholder: placeholder)
        } }
    }

    public nonisolated init<A: AttachmentContent>(
        make: @escaping @MainActor @Sendable (inout RealityViewContent, RealityViewAttachments) async -> Void,
        update: (@MainActor (inout RealityViewContent, RealityViewAttachments) -> Void)? = nil,
        @AttachmentContentBuilder attachments: @escaping () -> A
    ) where Content == RealityViewAttachmentBuilderContent<A, RealityViewContent.Body<RealityViewDefaultPlaceholder>> {
        self.init(make: make, update: update, placeholder: { RealityViewDefaultPlaceholder() }, attachments: attachments)
    }
}

/// A `RealityView` with attachments.
@MainActor
public struct RealityViewAttachmentBuilderContent<Attachment: AttachmentContent, Content: View>: View {
    let content: @MainActor (AttachmentHolder) -> Content
    @State private var holder = AttachmentHolder()

    nonisolated init(content: @escaping @MainActor (AttachmentHolder) -> Content) {
        self.content = content
    }

    public var body: some View {
        content(holder)
    }
}

/// The entities of a view's attachments, the same from one update to the next.
@MainActor
final class AttachmentHolder {
    private var entities: [AnyHashable: ViewAttachmentEntity] = [:]

    nonisolated init() {}

    var attachments: RealityViewAttachments { RealityViewAttachments(entities: entities) }

    func update(_ content: some AttachmentContent, in model: RealityViewModel) {
        var found: [AnyHashable: ViewAttachmentEntity] = [:]
        for attached in content._attachments {
            if let entity = entities[attached.id] {
                entity.attachment.panel.show(attached.view)
                found[attached.id] = entity
            } else {
                let entity = ViewAttachmentEntity(), component = ViewAttachmentComponent(id: attached.id, attached.view)
                component.panel.scene = model.view.scene
                entity.attachment = component
                found[attached.id] = entity
            }
        }
        // One that's no longer declared isn't shown.
        for (id, entity) in entities where found[id] == nil { entity.removeFromParent(); model.view.scene.removeRoot(entity) }
        entities = found
    }
}

/// What's shown until a `RealityView`'s made its content: nothing.
public struct RealityViewDefaultPlaceholder: View {
    nonisolated init() {}
    public var body: some View { Color.clear }
}

/// What a view of entities holds, as RealityKit's `RealityViewContentProtocol`.
@MainActor
public protocol RealityViewContentProtocol {
    associatedtype Entities: EntityCollection

    var entities: Entities { get nonmutating set }

    func subscribe<E: Event>(to event: E.Type, on sourceObject: (any EventSource)?, componentType: (any Component.Type)?,
                             _ handler: @escaping (E) -> Void) -> EventSubscription
}

public extension RealityViewContentProtocol {

    func add(_ entity: Entity) {
        var entities = entities
        entities.append(entity)
    }

    func remove(_ entity: Entity) {
        var entities = entities
        entities.remove(entity)
    }

    func subscribe<E: Event>(to event: E.Type, on sourceObject: (any EventSource)?, _ handler: @escaping (E) -> Void) -> EventSubscription {
        subscribe(to: event, on: sourceObject, componentType: nil, handler)
    }

    func subscribe<E: Event>(to event: E.Type, componentType: (any Component.Type)? = nil,
                             _ handler: @escaping (E) -> Void) -> EventSubscription {
        subscribe(to: event, on: nil, componentType: componentType, handler)
    }
}

/// The entities a `RealityView` holds: changing it changes them.
@MainActor
public struct RealityViewEntityCollection: @MainActor EntityCollection {
    let scene: SceneReality.Scene

    public typealias Element = Entity
    public typealias Index = Int

    public var startIndex: Int { 0 }
    public var endIndex: Int { scene.roots.count }
    public var count: Int { scene.roots.count }
    public subscript(index: Int) -> Entity { scene.roots[index] }
    public func index(after i: Int) -> Int { i + 1 }

    public mutating func append<S: Sequence>(contentsOf sequence: S) where S.Element: Entity {
        for entity in Array(sequence) { scene.addRoot(entity) }
    }
    public mutating func insert<S: Sequence>(contentsOf sequence: S, beforeIndex index: Int) where S.Element: Entity {
        scene.insertRoots(Array(sequence), at: index)
    }
    public mutating func remove(_ child: Entity) { scene.removeRoot(child) }
    public mutating func remove(at index: Int) { scene.removeRoot(scene.roots[index]) }
    public mutating func removeAll() { for entity in scene.roots { scene.removeRoot(entity) } }
    public mutating func replaceAll<S: Sequence>(_ children: S) where S.Element: Entity {
        let children = Array(children)
        removeAll()
        append(contentsOf: children)
    }
}

/// What a `RealityView`'s closures work on, as RealityKit's `RealityViewCameraContent`.
@MainActor
public struct RealityViewCameraContent: @MainActor RealityViewContentProtocol {

    public typealias Entities = RealityViewEntityCollection

    let model: RealityViewModel

    public var entities: RealityViewEntityCollection {
        get { RealityViewEntityCollection(scene: model.view.scene) }
        nonmutating set {}
    }

    /// Always virtual here: the device isn't tracked.
    public var camera: RealityViewCamera {
        get { model.camera }
        set { model.camera = newValue }
    }

    /// What the view's `CameraControls` move the camera around; nil for the middle of everything.
    public var cameraTarget: Entity? {
        get { model.cameraTarget }
        set { model.cameraTarget = newValue }
    }

    public var environment: RealityViewEnvironment {
        get { model.environment }
        set { model.environment = newValue }
    }

    /// Where sounds are heard from; nil for the camera.
    public var audioListener: Entity? {
        get { model.view.audioListener }
        set { model.view.audioListener = newValue }
    }

    public var renderingEffects: RealityViewRenderingEffects {
        get { model.renderingEffects }
        set { model.renderingEffects = newValue }
    }

    public func subscribe<E: Event>(to event: E.Type, on sourceObject: (any EventSource)?, componentType: (any Component.Type)?,
                                    _ handler: @escaping (E) -> Void) -> EventSubscription {
        model.view.scene.subscribe(to: event, on: sourceObject, componentType: componentType, handler)
    }

    /// Shows what the closure changes of entities' components changing as SwiftUI's are in the update it's called in: at
    /// once where they aren't animated.
    public func animate(body: () -> Void, completion: (() -> Void)? = nil) {
        guard let animation = model.animation else {
            body()
            completion?()
            return
        }
        Entity.animate(animation, body: body, completion: completion)
    }

    /// A `RealityView` with its placeholder.
    public struct Body<Placeholder: View>: View {
        let make: @MainActor @Sendable (inout RealityViewCameraContent) async -> Void
        nonisolated(unsafe) let update: (@MainActor (inout RealityViewCameraContent) -> Void)?
        nonisolated(unsafe) let placeholder: Placeholder

        nonisolated init(make: @escaping @MainActor @Sendable (inout RealityViewCameraContent) async -> Void,
                         update: (@MainActor (inout RealityViewCameraContent) -> Void)?, placeholder: Placeholder) {
            self.make = make
            self.update = update
            self.placeholder = placeholder
        }

        public var body: some View {
            RealityViewStage(isRealSize: false, make: { [make] model in
                var content = RealityViewCameraContent(model: model)
                await make(&content)
            }, update: { [update] model in
                var content = RealityViewCameraContent(model: model)
                update?(&content)
            }, placeholder: placeholder)
        }
    }
}

/// What the closures of a `RealityView` with attachments work on, as RealityKit's `RealityViewContent` on Apple Vision
/// Pro, whose person is the camera: it's seen from 2 m in front of the view, at 1360 points a metre.
@MainActor
public struct RealityViewContent: @MainActor RealityViewContentProtocol {

    public typealias Entities = RealityViewEntityCollection

    let model: RealityViewModel

    public var entities: RealityViewEntityCollection {
        get { RealityViewEntityCollection(scene: model.view.scene) }
        nonmutating set {}
    }

    public func subscribe<E: Event>(to event: E.Type, on sourceObject: (any EventSource)?, componentType: (any Component.Type)?,
                                    _ handler: @escaping (E) -> Void) -> EventSubscription {
        model.view.scene.subscribe(to: event, on: sourceObject, componentType: componentType, handler)
    }

    /// As `RealityViewCameraContent.animate` does.
    public func animate(body: () -> Void, completion: (() -> Void)? = nil) {
        RealityViewCameraContent(model: model).animate(body: body, completion: completion)
    }

    public struct Body<Placeholder: View>: View {
        let make: @MainActor @Sendable (inout RealityViewContent) async -> Void
        nonisolated(unsafe) let update: (@MainActor (inout RealityViewContent) -> Void)?
        nonisolated(unsafe) let placeholder: Placeholder

        nonisolated init(make: @escaping @MainActor @Sendable (inout RealityViewContent) async -> Void,
                         update: (@MainActor (inout RealityViewContent) -> Void)?, placeholder: Placeholder) {
            self.make = make
            self.update = update
            self.placeholder = placeholder
        }

        public var body: some View {
            RealityViewStage(isRealSize: true, make: { [make] model in
                var content = RealityViewContent(model: model)
                await make(&content)
            }, update: { [update] model in
                var content = RealityViewContent(model: model)
                update?(&content)
            }, placeholder: placeholder)
        }
    }
}

/// What every `RealityView` shows: the scene, what's presented over it, and its gestures.
struct RealityViewStage<Placeholder: View>: View {
    /// Whether it's seen at 1360 points a metre, however big the view is.
    let isRealSize: Bool
    let make: @MainActor @Sendable (RealityViewModel) async -> Void
    let update: @MainActor (RealityViewModel) -> Void
    let placeholder: Placeholder

    @State private var model = RealityViewModel()
    @Environment(\.realityViewCameraControls) private var controls
    @Environment(\.realityViewLayoutOption) private var layout

    var body: some View {
        GeometryReader { geometry in
            let _ = isRealSize ? model.look(at: model.focusPoint(for: layout), points: pointsPerMetre, height: geometry.size.height) : ()
            ZStack {
                RealityViewHost(model: model, isReady: model.isReady, update: update, geometry: geometry, layout: isRealSize ? .flexible : layout)
                if !model.isReady { placeholder }
                PresentationLayer(model: model)
                AnimationRunner(model: model)
            }
        }
        .frame(width: layout == .fixedSize ? model.contentSize?.width : nil, height: layout == .fixedSize ? model.contentSize?.height : nil)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            if case .active(let point) = phase { model.pointerMoved(to: point) } else { model.pointerMoved(to: nil) }
        }
        .gesture(OwnGesture(model: model))
        #if !os(tvOS)
        .simultaneousGesture(ManipulationGesture(model: model))
        .simultaneousGesture(CameraDrag(model: model, mode: controls.mode), isEnabled: controls != .none)
        #endif
        .task {
            guard !model.isReady else { return }
            await make(model)
            model.measure()
            model.isReady = true
        }
    }
}

/// What a `RealityView` is made of, for as long as it's shown.
@MainActor
@Observable
final class RealityViewModel {

    @ObservationIgnored let view: ARView
    var isReady = false

    /// How big its content is, for a view fixed to its size.
    var contentSize: CGSize?

    /// The entity under the pointer that takes input.
    var entity: Entity?

    /// The entities with something to present.
    var presented: [Presented] = []

    /// An entity and what it presents, kept together so that a change to what's presented is one to the list: the same
    /// entities again wouldn't be drawn again.
    struct Presented: Identifiable {
        let entity: Entity
        let component: PresentationComponent

        var id: Entity.ID { entity.id }
    }

    /// What the pointer's picked up.
    @ObservationIgnored var manipulation: Manipulation?
    @ObservationIgnored var manipulationReturn: EventSubscription?

    /// The place in the scene that's in the view's middle, and the points a metre there, as SwiftUI's spaces have them.
    @ObservationIgnored private(set) var planeShown = SIMD3<Float>(0, 0, 0)
    @ObservationIgnored private(set) var pointsShown = pointsPerMetre

    @ObservationIgnored private var listening: [EventSubscription] = []
    @ObservationIgnored var geometry: GeometryProxy?
    /// How the state an update's for was changed.
    @ObservationIgnored var animation: Animation?
    @ObservationIgnored var camera = RealityViewCamera.virtual
    @ObservationIgnored weak var cameraTarget: Entity?
    @ObservationIgnored var environment = RealityViewEnvironment.default { didSet { apply() } }
    @ObservationIgnored var renderingEffects = RealityViewRenderingEffects() { didSet { apply() } }

    init() {
        let view = RealityHostView(frame: .zero)
        self.view = view
        #if !os(tvOS)
        view.panels = PanelShade(in: view)
        #endif
        view.touched = { [weak self] point in self?.pointerMoved(to: point) }
        apply()
        func listen<E: Event>(_ event: E.Type) {
            listening.append(view.scene.subscribe(to: event, componentType: PresentationComponent.self) { [weak self] _ in
                // What's about to go has gone by then.
                Task { @MainActor in self?.findPresented() }
            })
        }
        listen(ComponentEvents.DidAdd.self)
        listen(ComponentEvents.DidChange.self)
        listen(ComponentEvents.WillRemove.self)
    }

    private func findPresented() {
        presented = view.scene.performQuery(EntityQuery(where: .has(PresentationComponent.self))).compactMap { entity in
            entity.components[PresentationComponent.self].map { Presented(entity: entity, component: $0) }
        }
    }

    /// Sees a plane facing +z through a point, in the view's middle, at some points a metre, as from 2 m in front of a
    /// view that's as big as it is.
    func look(at point: SIMD3<Float>, points: CGFloat, height: CGFloat) {
        planeShown = point
        pointsShown = points
        guard height > 0 else { return }
        let distance = 2 * Float(pointsPerMetre / points)
        view.scene.viewPlacement = Transform(translation: point + SIMD3(0, 0, distance))
        view.scene.viewLens = PerspectiveCameraComponent(near: 0.005 * distance, fieldOfViewInDegrees: 2 * atan(Float(height / points) / 2 / distance) * 180 / .pi)
    }

    /// What's in the middle of a view at its real size.
    func focusPoint(for layout: RealityViewLayoutOption) -> SIMD3<Float> {
        guard layout != .flexible, isReady else { return .zero }
        let bounds = view.scene.visualBounds
        return bounds.isEmpty ? .zero : bounds.center
    }

    private func apply() {
        if let skybox = environment.skybox {
            view.environment.background = .skybox(skybox)
            view.isBackgroundClear = false
        } else {
            view.environment.background = .color(.black)
            view.isBackgroundClear = true
        }
        view.sampleCount = renderingEffects.antialiasing == .multisample4X ? 4 : 1
        view.postProcessEffect = renderingEffects.customPostProcessing.object
    }

    /// Sees how big its content is: at RealityKit's 1360 points a metre, where a view is as big as what's in it.
    func measure() {
        let bounds = view.scene.visualBounds
        contentSize = bounds.isEmpty ? nil : CGSize(width: CGFloat(bounds.extents.x) * 1360, height: CGFloat(bounds.extents.y) * 1360)
    }

    // MARK: Points

    /// A point in SwiftUI's space for the view, whose y runs down, as one of the view's.
    func viewPoint(_ point: CGPoint) -> CGPoint {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        CGPoint(x: point.x, y: view.bounds.height - point.y)
        #else
        point
        #endif
    }

    /// A point of another of SwiftUI's spaces in the view's.
    func viewPoint(_ point: CGPoint, in space: some CoordinateSpaceProtocol) -> CGPoint {
        let origin = geometry?.frame(in: space).origin ?? .zero
        return viewPoint(CGPoint(x: point.x - origin.x, y: point.y - origin.y))
    }

    func pointerMoved(to point: CGPoint?) {
        let place = point.map(viewPoint(_:))
        view.pointerMoved(to: place)
        let hit = place.flatMap { view.entity(at: $0) }.flatMap { $0.takesInput(.all) ? $0 : nil }
        if hit !== entity { entity = hit }
        EntityPointer.shared.moved(hit == nil && point == nil ? nil : self, over: hit)
    }

    /// What the entity under the pointer does with gestures itself.
    var entityGesture: AnyGesture<Void>? {
        var next = entity
        while let entity = next {
            if let gesture = entity.components[GestureComponent.self] { return gesture.gesture }
            next = entity.parent
        }
        return nil
    }

    // MARK: The camera

    /// Where camera controls move around.
    private var focus: SIMD3<Float> {
        if let cameraTarget { return cameraTarget.visualBounds(recursive: true, relativeTo: nil).centerOrOrigin(of: cameraTarget) }
        let bounds = view.scene.visualBounds
        return bounds.isEmpty ? .zero : bounds.center
    }

    /// Moves the camera as a drag so far from where it was does.
    func drag(_ mode: CameraControls.Mode, by translation: CGSize, from start: Transform) {
        let height = max(view.bounds.height, 1)
        let x = Float(translation.width / height), y = Float(translation.height / height)
        let focus = focus, away = start.translation - focus, distance = max(away.length, 1e-3)
        var place = start
        func turn(_ rotation: Quaternion) -> Quaternion { (rotation * start.rotation).normalized }
        let right = start.rotation.act(SIMD3(1, 0, 0)), up = start.rotation.act(SIMD3(0, 1, 0))
        switch mode {
        case .none: return
        case .orbit:
            let turned = Quaternion(angle: -x * .pi, around: SIMD3(0, 1, 0)) * Quaternion(angle: -y * .pi, around: right)
            place.rotation = turn(turned)
            place.translation = focus + turned.act(away)
        case .tilt:
            place.rotation = turn(Quaternion(angle: x, around: SIMD3(0, 1, 0)) * Quaternion(angle: y, around: right))
        case .pan:
            place.translation = start.translation - right * (x * distance) + up * (y * distance)
        case .dolly:
            place.translation = focus + away * Float(exp(Double(y) * 2))
        }
        if let camera = view.scene.activeCamera { camera.setTransformMatrix(place.matrix, relativeTo: nil) } else { view.scene.viewPlacement = place }
    }
}

private extension BoundingBox {
    @MainActor
    func centerOrOrigin(of entity: Entity) -> SIMD3<Float> {
        isEmpty ? entity.position(relativeTo: nil) : center
    }
}

/// An `ARView` that says where it's touched before gestures hear of it.
private final class RealityHostView: ARView {
    var touched: ((CGPoint) -> Void)?
    #if !os(tvOS)
    var panels: PanelShade?
    #endif

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        let own = convert(point, from: superview)
        touched?(CGPoint(x: own.x, y: bounds.height - own.y))
        if let pressed = panels?.pressed(at: own) { return pressed }
        return hit
    }
    #else
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        touched?(point)
        #if !os(tvOS)
        if let pressed = panels?.pressed(at: point) { return pressed }
        #endif
        return hit
    }
    #endif
}

/// Puts the view among SwiftUI's, and runs updates.
struct RealityViewHost {
    let model: RealityViewModel
    let isReady: Bool
    let update: (@MainActor (RealityViewModel) -> Void)?
    let geometry: GeometryProxy
    let layout: RealityViewLayoutOption

    @MainActor
    func update(_ transaction: Transaction) {
        model.geometry = geometry
        guard isReady else { return }
        model.animation = transaction.disablesAnimations ? nil : transaction.animation
        update?(model)
        model.animation = nil
        if layout == .centered, model.view.scene.viewPlacement == nil {
            let bounds = model.view.scene.visualBounds
            if !bounds.isEmpty { model.view.scene.viewPlacement = Transform(translation: bounds.center + SIMD3(0, 0, 2)) }
        }
    }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
extension RealityViewHost: NSViewRepresentable {
    func makeNSView(context: Context) -> ARView { model.view }
    func updateNSView(_ view: ARView, context: Context) { update(context.transaction) }
}
#else
extension RealityViewHost: UIViewRepresentable {
    func makeUIView(context: Context) -> ARView { model.view }
    func updateUIView(_ view: ARView, context: Context) { update(context.transaction) }
}
#endif

// MARK: - What it's shown with

/// Which camera a `RealityView`'s seen through, as RealityKit's `RealityViewCamera`.
public struct RealityViewCamera: Sendable {
    let isTracking: Bool

    /// The entities' own, or one that stays where it is.
    public static var virtual: RealityViewCamera { RealityViewCamera(isTracking: false) }

    /// The device's, which can't be tracked here: it's seen as with `virtual`.
    public static var spatialTracking: RealityViewCamera { RealityViewCamera(isTracking: true) }
}

/// What lights a `RealityView` and is behind it, as RealityKit's `RealityViewEnvironment`.
public struct RealityViewEnvironment: Sendable {
    let skybox: EnvironmentResource?

    /// Plain light, and whatever's behind the view.
    public static var `default`: RealityViewEnvironment { RealityViewEnvironment(skybox: nil) }

    public static func skybox(_ skybox: EnvironmentResource) -> RealityViewEnvironment { RealityViewEnvironment(skybox: skybox) }
}

/// How a `RealityView`'s frames are finished, as RealityKit's `RealityViewRenderingEffects`. Motion blur, depth of field
/// and grain match a device camera's, so they're kept, not drawn, as the dynamic range is.
public struct RealityViewRenderingEffects: Sendable {
    public var motionBlur = RealityViewRenderingEffectMode.default
    public var depthOfField = RealityViewRenderingEffectMode.default
    public var cameraGrain = RealityViewRenderingEffectMode.default
    public var antialiasing = AntialiasingMode.multisample4X
    public var dynamicRange = RealityViewDynamicRange.default
    public var customPostProcessing = RealityViewPostProcessEffect.none
}

/// Metal work over a `RealityView`'s frames, as RealityKit's `RealityViewPostProcessEffect`.
public struct RealityViewPostProcessEffect: Sendable {
    let object: (any PostProcessEffect)?

    public static var none: RealityViewPostProcessEffect { RealityViewPostProcessEffect(object: nil) }
    public static func effect(_ object: some PostProcessEffect) -> RealityViewPostProcessEffect { RealityViewPostProcessEffect(object: object) }
}

public struct RealityViewRenderingEffectMode: Hashable, Sendable {
    private let mode: Int
    public static var `default`: RealityViewRenderingEffectMode { RealityViewRenderingEffectMode(mode: 0) }
    public static var enabled: RealityViewRenderingEffectMode { RealityViewRenderingEffectMode(mode: 1) }
    public static var disabled: RealityViewRenderingEffectMode { RealityViewRenderingEffectMode(mode: 2) }
}

public struct RealityViewDynamicRange: Hashable, Sendable {
    private let range: Int
    public static var `default`: RealityViewDynamicRange { RealityViewDynamicRange(range: 0) }
    public static var standard: RealityViewDynamicRange { RealityViewDynamicRange(range: 1) }
}

/// How a `RealityView` takes up space, as RealityKit's `RealityViewLayoutOption`.
public struct RealityViewLayoutOption: Equatable, Sendable {
    private let option: Int

    /// All there is.
    public static let flexible = RealityViewLayoutOption(option: 0)
    /// All there is, its content in the middle.
    public static let centered = RealityViewLayoutOption(option: 1)
    /// As much as its content does once it's made, at 1360 points a metre.
    public static let fixedSize = RealityViewLayoutOption(option: 2)
}

extension EnvironmentValues {

    /// How dragging over `RealityView`s moves their cameras.
    @Entry public var realityViewCameraControls: CameraControls = .none

    @Entry var realityViewLayoutOption: RealityViewLayoutOption = .flexible
}

public extension View {

    func realityViewCameraControls(_ controls: CameraControls) -> some View {
        environment(\.realityViewCameraControls, controls)
    }

    func realityViewLayoutBehavior(_ layoutOption: RealityViewLayoutOption) -> some View {
        environment(\.realityViewLayoutOption, layoutOption)
    }
}

/// What the entity under the pointer does with gestures itself. A gesture's body is made again as a press begins, where a
/// view's would be too late.
private struct OwnGesture: Gesture {
    let model: RealityViewModel

    var body: some Gesture<Void> { model.entityGesture }
}

#if !os(tvOS)
/// Moves a view's camera with a drag.
private struct CameraDrag: Gesture {
    let model: RealityViewModel
    let mode: CameraControls.Mode
    @GestureState private var start: Transform?

    var body: some Gesture {
        DragGesture()
            .updating($start) { value, start, _ in
                guard model.manipulation == nil else { return }
                let from = start ?? model.view.cameraTransform
                start = from
                model.drag(mode, by: value.translation, from: from)
            }
    }
}
#endif

// MARK: - Animation

/// Animations of entities' components, which SwiftUI times: a view of one's progress runs in a `RealityView`.
@MainActor
@Observable
final class AnimationRuns {
    static let shared = AnimationRuns()

    struct Run: Identifiable {
        let id = UUID()
        let animation: Animation
        let changes: ImplicitChanges
        let completion: (() -> Void)?
    }

    var runs: [Run] = []
    /// The views that can run them, the first of which does.
    @ObservationIgnored var hosts: [ObjectIdentifier] = []
    var runner: ObjectIdentifier?

    func appeared(_ host: RealityViewModel) {
        hosts.append(ObjectIdentifier(host))
        runner = hosts.first
    }

    func disappeared(_ host: RealityViewModel) {
        hosts.removeAll { $0 == ObjectIdentifier(host) }
        runner = hosts.first
        guard hosts.isEmpty else { return }
        for run in runs { finish(run) }
    }

    func finish(_ run: Run) {
        guard let index = runs.firstIndex(where: { $0.id == run.id }) else { return }
        runs.remove(at: index)
        run.changes.finish()
        run.completion?()
    }
}

private struct AnimationRunner: View {
    let model: RealityViewModel

    var body: some View {
        let runs = AnimationRuns.shared
        ZStack {
            if runs.runner == ObjectIdentifier(model) {
                ForEach(runs.runs) { RunView(run: $0) }
            }
        }
        .frame(width: 0, height: 0)
        .onAppear { runs.appeared(model) }
        .onDisappear { runs.disappeared(model) }
    }

    private struct RunView: View {
        let run: AnimationRuns.Run
        @State private var progress: Double = 0

        var body: some View {
            Color.clear
                .modifier(Showing(progress: progress, changes: run.changes))
                .onAppear {
                    withAnimation(run.animation, completionCriteria: .removed) { progress = 1 } completion: { AnimationRuns.shared.finish(run) }
                }
        }
    }

    /// Shows the changes as far along as SwiftUI has the animation.
    private struct Showing: ViewModifier, @preconcurrency Animatable {
        var progress: Double
        let changes: ImplicitChanges

        var animatableData: Double {
            get { progress }
            set {
                progress = newValue
                changes.show(Float(newValue))
            }
        }

        func body(content: Content) -> some View { content }
    }
}

public extension Entity {

    /// Shows what the closure changes of entities' components changing as an animation of SwiftUI's times it: places,
    /// opacity, lights and levels of sound. With no `RealityView` shown they change at once.
    static func animate(_ animation: Animation, body: () -> Void, completion: (() -> Void)? = nil) {
        let runs = AnimationRuns.shared
        guard !runs.hosts.isEmpty else {
            body()
            completion?()
            return
        }
        let changes = ImplicitChanges(body)
        runs.runs.append(AnimationRuns.Run(animation: animation, changes: changes, completion: completion))
    }
}

public extension Binding where Value == Entity.Observable.Components {

    /// A component of an entity's, to bind a control to.
    subscript<C: Component>(componentType: C.Type) -> Binding<C?> {
        Binding<C?>(get: { wrappedValue[componentType] }, set: { wrappedValue[componentType] = $0 })
    }

    subscript<C: _ImplicitlyAnimatableBuiltinComponent>(componentType: C.Type) -> Binding<C?> {
        Binding<C?>(get: { wrappedValue[componentType] }, set: { wrappedValue[componentType] = $0 })
    }
}
#endif

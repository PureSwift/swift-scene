#if canImport(SwiftUI) && !os(watchOS)
import Combine
import Foundation
import SceneCore
@_spi(SceneRealityEngine) public import SceneReality
public import SwiftUI

/// Points a metre, as views among entities are drawn and entities among views are seen.
let pointsPerMetre: CGFloat = 1360

// MARK: - Components

/// A SwiftUI view on a panel at an entity, as RealityKit's `ViewAttachmentComponent`: facing its z, at 1360 points a
/// metre. It's drawn again as what it shows changes. In a `RealityView` it's the view itself that's shown, and its controls can
/// be used; elsewhere, and on tvOS, it's a picture.
public struct ViewAttachmentComponent: TransientComponent, Identifiable {

    public typealias ID = AnyHashable

    public let id: AnyHashable
    let panel: ViewPanel

    public init<Content: View>(rootView: Content) {
        self.init(id: AnyHashable(UUID()), AnyView(rootView))
    }

    init(id: AnyHashable, _ view: AnyView) {
        self.id = id
        panel = ViewPanel(view)
        _ = Self.drawing
    }

    /// The panel's, in the entity's space; empty before it's been drawn, where it's asked off the main thread.
    public var bounds: BoundingBox {
        let panel = panel
        if Thread.isMainThread { MainActor.assumeIsolated { _ = panel.model() } }
        let size = panel.size
        guard size.x > 0, size.y > 0 else { return .empty }
        return BoundingBox(min: SIMD3(-size.x / 2, -size.y / 2, 0), max: SIMD3(size.x / 2, size.y / 2, 0))
    }

    /// Has the engine draw it, once.
    private static let drawing: Void = {
        MainActor.assumeIsolated {
            Entity.componentDrawings.append { $0.components[ViewAttachmentComponent.self]?.panel.model(in: $0.scene) }
        }
    }()
}

/// A view's picture, made when it's drawn and again when the view's changed.
final class ViewPanel: @unchecked Sendable {

    /// Set before it's shared, and on the main actor from then on.
    private var view: AnyView
    @MainActor private var renderer: ImageRenderer<AnyView>?
    @MainActor private var changes: AnyCancellable?
    @MainActor private var isCurrent = false
    @MainActor private var made: ModelComponent?
    /// The scene views in it are told of.
    @MainActor weak var scene: SceneReality.Scene?

    private let lock = NSLock()
    private var measured = SIMD2<Float>(0, 0)

    /// In metres.
    var size: SIMD2<Float> { lock.withLock { measured } }

    init(_ view: AnyView) {
        self.view = view
    }

    /// Shows another view, or the same with other values, whose state goes on.
    @MainActor
    func show(_ view: AnyView) {
        self.view = view
        #if !os(tvOS)
        host?.show(placed)
        #endif
        renderer?.content = placed
        isCurrent = false
    }

    @MainActor private var placed: AnyView { AnyView(view.environment(\.realityKitScene, scene)) }

    #if !os(tvOS)
    /// The view itself, where it's in a `RealityView`.
    @MainActor private weak var host: PanelHost?
    #endif

    @MainActor
    func model(in shown: SceneReality.Scene? = nil) -> ModelComponent? {
        #if !os(tvOS)
        if let shade = PanelShade.shade(of: shown ?? scene) {
            if scene == nil { scene = shown }
            let host = shade.host(for: self, showing: placed)
            if self.host !== host {
                self.host = host
                (renderer, changes) = (nil, nil)
            }
            if let seen = host.picture() { make(of: seen.image, size: SIMD2(Float(seen.size.width), Float(seen.size.height)) / Float(pointsPerMetre)) }
            return made
        }
        #endif
        if isCurrent { return made }
        let renderer = renderer ?? ImageRenderer(content: placed)
        if self.renderer == nil {
            renderer.scale = 2
            self.renderer = renderer
            changes = renderer.objectWillChange.sink { [weak self] in
                MainActor.assumeIsolated { self?.isCurrent = false }
            }
        }
        isCurrent = true
        made = nil
        if let image = renderer.cgImage {
            make(of: image, size: SIMD2(Float(image.width), Float(image.height)) / Float(renderer.scale * pointsPerMetre))
        } else {
            lock.withLock { measured = SIMD2(0, 0) }
        }
        return made
    }

    /// Makes its panel, so big in metres.
    @MainActor
    private func make(of image: CGImage, size: SIMD2<Float>) {
        made = nil
        guard image.width > 0, image.height > 0, let texture = try? TextureResource.generate(from: image, options: .init(semantic: .color)) else {
            lock.withLock { measured = SIMD2(0, 0) }
            return
        }
        lock.withLock { measured = size }
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: .white, texture: .init(texture))
        material.blending = .transparent(opacity: 1.0)
        made = ModelComponent(mesh: .generatePlane(width: size.x, height: size.y), materials: [material])
    }
}

/// An entity that shows one of a `RealityView`'s attachments, as RealityKit's `ViewAttachmentEntity`: add it to the view's
/// content, where it's wanted.
public class ViewAttachmentEntity: Entity {

    public var attachment: ViewAttachmentComponent {
        get { components[ViewAttachmentComponent.self] ?? ViewAttachmentComponent(rootView: EmptyView()) }
        set { components.set(newValue) }
    }

    public required init() { super.init() }
}

/// What a `RealityView`'s closures find its attachments in, by the identifiers they were given.
public struct RealityViewAttachments {
    let entities: [AnyHashable: ViewAttachmentEntity]

    public func entity(for id: some Hashable) -> ViewAttachmentEntity? { entities[AnyHashable(id)] }
}

// MARK: - Declaring them

/// Views for a `RealityView` to show among its entities, as RealityKit's `AttachmentContent`.
@MainActor
public protocol AttachmentContent {
    associatedtype Body: AttachmentContent

    @AttachmentContentBuilder var body: Body { get }

    /// The views in it, by their identifiers.
    var _attachments: [_AttachedView] { get }
}

public extension AttachmentContent {
    var _attachments: [_AttachedView] { body._attachments }
}

/// A view, by its identifier.
@MainActor
public struct _AttachedView {
    let id: AnyHashable
    let view: AnyView
}

/// A view to show at an entity, as RealityKit's `Attachment`.
@MainActor
public struct Attachment<Content: View>: AttachmentContent {
    public typealias Body = Never

    public var id: AnyHashable
    public var content: Content

    public init(id: AnyHashable, @ViewBuilder _ content: @escaping () -> Content) {
        self.id = id
        self.content = content()
    }

    public var body: Never { fatalError("An attachment has no body") }
    public var _attachments: [_AttachedView] { [_AttachedView(id: id, view: AnyView(content))] }
}

extension Never: AttachmentContent {
    @MainActor @preconcurrency public var body: Never { fatalError("There's never one") }
    public var _attachments: [_AttachedView] { [] }
}

extension Optional: AttachmentContent where Wrapped: AttachmentContent {
    public typealias Body = Never
    public var body: Never { fatalError("It has no body") }
    public var _attachments: [_AttachedView] { self?._attachments ?? [] }
}

extension ForEach: AttachmentContent where Content: AttachmentContent {
    public typealias Body = Never
    public var body: Never { fatalError("It has no body") }
    public var _attachments: [_AttachedView] { data.flatMap { content($0)._attachments } }
}

extension ForEach where Content: AttachmentContent {

    /// SwiftUI only makes ones of views where it's older than 2026's, so one's made of those and given other content,
    /// as SwiftUI's own initializers do there: what it holds is laid out the same for any.
    nonisolated fileprivate static func making(_ views: ForEach<Data, ID, EmptyView>, _ content: @escaping (Data.Element) -> Content) -> Self {
        var made = unsafeBitCast(views, to: Self.self)
        made.content = content
        return made
    }
}

public extension ForEach where Content: AttachmentContent {

    nonisolated init(_ data: Data, id: KeyPath<Data.Element, ID>, @AttachmentContentBuilder content: @escaping (Data.Element) -> Content) {
        self = Self.making(ForEach<Data, ID, EmptyView>(data, id: id) { _ in EmptyView() }, content)
    }
}

public extension ForEach where ID == Data.Element.ID, Content: AttachmentContent, Data.Element: Identifiable {

    nonisolated init(_ data: Data, @AttachmentContentBuilder content: @escaping (Data.Element) -> Content) {
        self = Self.making(ForEach<Data, ID, EmptyView>(data) { _ in EmptyView() }, content)
    }
}

/// None.
@MainActor
public struct EmptyAttachmentContent: AttachmentContent {
    public typealias Body = Never
    public init() {}
    public var body: Never { fatalError("It has no body") }
    public var _attachments: [_AttachedView] { [] }
}

/// Attachments of any type.
@MainActor
public struct AnyAttachmentContent: AttachmentContent {
    public typealias Body = Never
    private let content: any AttachmentContent

    public init<Content: AttachmentContent>(_ content: Content) {
        self.content = content
    }

    public var body: Never { fatalError("It has no body") }
    public var _attachments: [_AttachedView] { content._attachments }
}

/// The attachments of one branch of an `if`.
public struct ConditionalAttachmentContent<TrueContent, FalseContent> {
    enum Branch {
        case first(TrueContent)
        case second(FalseContent)
    }

    let branch: Branch
}

extension ConditionalAttachmentContent: AttachmentContent where TrueContent: AttachmentContent, FalseContent: AttachmentContent {
    public typealias Body = Never
    public var body: Never { fatalError("It has no body") }

    public var _attachments: [_AttachedView] {
        switch branch {
        case .first(let content): content._attachments
        case .second(let content): content._attachments
        }
    }
}

/// Several, one after another.
@MainActor
public struct TuplePackAttachmentContent<each T: AttachmentContent>: AttachmentContent {
    public typealias Body = Never
    private let content: (repeat each T)

    init(_ content: repeat each T) {
        self.content = (repeat each content)
    }

    public var body: Never { fatalError("It has no body") }

    public var _attachments: [_AttachedView] {
        var found: [_AttachedView] = []
        repeat found += (each content)._attachments
        return found
    }
}

/// Puts together a `RealityView`'s attachments, as RealityKit's `AttachmentContentBuilder`.
@resultBuilder
@MainActor
public struct AttachmentContentBuilder {

    public static func buildExpression<Content: AttachmentContent>(_ content: Content) -> Content { content }

    public static func buildBlock() -> EmptyAttachmentContent { EmptyAttachmentContent() }

    public static func buildBlock<Content: AttachmentContent>(_ content: Content) -> Content { content }

    @_disfavoredOverload
    public static func buildBlock<each Content: AttachmentContent>(_ content: repeat each Content) -> TuplePackAttachmentContent<repeat each Content> {
        TuplePackAttachmentContent(repeat each content)
    }

    public static func buildIf<Content: AttachmentContent>(_ content: Content?) -> Content? { content }

    public static func buildEither<TrueContent: AttachmentContent, FalseContent: AttachmentContent>(first: TrueContent)
        -> ConditionalAttachmentContent<TrueContent, FalseContent> {
        ConditionalAttachmentContent(branch: .first(first))
    }

    public static func buildEither<TrueContent: AttachmentContent, FalseContent: AttachmentContent>(second: FalseContent)
        -> ConditionalAttachmentContent<TrueContent, FalseContent> {
        ConditionalAttachmentContent(branch: .second(second))
    }

    public static func buildLimitedAvailability(_ content: any AttachmentContent) -> some AttachmentContent { AnyAttachmentContent(content) }
}

// MARK: - Views over entities

/// A popover at an entity, as RealityKit's `PresentationComponent`: a `RealityView` shows it where the entity's seen.
public struct PresentationComponent: TransientComponent, @unchecked Sendable {

    public struct Configuration: Sendable {
        let arrowEdge: Edge?

        /// With its arrow at an edge of it; nil for whichever there's room at.
        public static func popover(arrowEdge: Edge?) -> Configuration { Configuration(arrowEdge: arrowEdge) }
    }

    let configuration: Configuration
    let content: AnyView
    private let binding: Binding<Bool>?
    private var own = true

    public init<Content: View>(isPresented: Binding<Bool>, configuration: Configuration, content: Content) {
        self.configuration = configuration
        self.content = AnyView(content)
        binding = isPresented
    }

    /// Shown until it's dismissed.
    public init<Content: View>(configuration: Configuration, content: Content) {
        self.configuration = configuration
        self.content = AnyView(content)
        binding = nil
    }

    public var isPresented: Bool {
        get { binding?.wrappedValue ?? own }
        set {
            own = newValue
            binding?.wrappedValue = newValue
        }
    }

    /// What its popover's shown by, on an entity.
    @MainActor
    func presenting(on entity: Entity) -> Binding<Bool> {
        binding ?? Binding { [weak entity] in
            entity?.components[PresentationComponent.self]?.isPresented ?? false
        } set: { [weak entity] in
            entity?.components[PresentationComponent.self]?.isPresented = $0
        }
    }
}

/// The popovers of a view's entities, at the points they're seen at.
struct PresentationLayer: View {
    let model: RealityViewModel

    var body: some View {
        ForEach(model.presented) { shown in
            let place = model.project(shown.entity.position(relativeTo: nil), to: .local) ?? .zero
            Popover(component: shown.component, isPresented: shown.component.presenting(on: shown.entity), scene: model.view.scene)
                .position(place)
        }
        .allowsHitTesting(false)
    }

    private struct Popover: View {
        let component: PresentationComponent
        let isPresented: Binding<Bool>
        let scene: SceneReality.Scene

        var body: some View {
            let base = Color.clear.frame(width: 1, height: 1)
            #if os(tvOS)
            base.sheet(isPresented: isPresented) { component.content.environment(\.realityKitScene, scene) }
            #else
            if let edge = component.configuration.arrowEdge {
                base.popover(isPresented: isPresented, arrowEdge: edge) { component.content.environment(\.realityKitScene, scene) }
            } else {
                base.popover(isPresented: isPresented) { component.content.environment(\.realityKitScene, scene) }
            }
            #endif
        }
    }
}

private struct SceneKey: EnvironmentKey {
    static var defaultValue: SceneReality.Scene? { nil }
}

public extension EnvironmentValues {

    /// The scene that a view's attached to an entity of, or presented from one of; nil for others.
    internal(set) var realityKitScene: SceneReality.Scene? {
        get { self[SceneKey.self] }
        set { self[SceneKey.self] = newValue }
    }
}
#endif

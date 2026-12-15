#if canImport(SwiftUI) && !os(watchOS)
public import Foundation
public import Observation
import SceneCore
@_spi(SceneRealityEngine) public import SceneReality
public import SwiftUI

/// Shows a model among SwiftUI's views, as RealityKit's `Model3D`: loaded as it's shown, in front of who's looking.
/// It's as big as the model at 1360 points a metre, or as it's let be when it's `resizable`.
public struct Model3D<Content: View>: View {
    private nonisolated(unsafe) let source: ModelSource
    private nonisolated(unsafe) let transaction: Transaction
    private nonisolated(unsafe) let content: (Model3DPhase) -> Content

    @State private var phase = Model3DPhase.empty

    private nonisolated init(_ source: ModelSource, _ transaction: Transaction = Transaction(),
                             content: @escaping (Model3DPhase) -> Content) {
        self.source = source
        self.transaction = transaction
        self.content = content
    }

    public var body: some View {
        // A stack, as a view that's empty until there's a model would never appear, to load it.
        ZStack { content(source.ready ?? phase) }
            .task(id: source.id) {
                guard source.ready == nil else { return }
                let found: Model3DPhase
                do {
                    found = .success(ResolvedModel3D(entity: try await source.load()))
                } catch {
                    found = .failure(error)
                }
                guard !Task.isCancelled else { return }
                withTransaction(transaction) { phase = found }
            }
    }

    public nonisolated init(url: URL) where Content == ResolvedModel3D {
        self.init(.url(url)) { $0.model ?? ResolvedModel3D(entity: nil) }
    }

    public nonisolated init<Model: View, Placeholder: View>(
        url: URL, @ViewBuilder content: @escaping (ResolvedModel3D) -> Model, @ViewBuilder placeholder: @escaping () -> Placeholder
    ) where Content == Model3DPlaceholderContent<Model, Placeholder> {
        self.init(.url(url)) { Model3DPlaceholderContent(phase: $0, model: content, placeholder: placeholder) }
    }

    public nonisolated init(url: URL, transaction: Transaction = Transaction(), @ViewBuilder content: @escaping (Model3DPhase) -> Content) {
        self.init(.url(url), transaction, content: content)
    }

    public nonisolated init(named name: String, bundle: Bundle? = nil) where Content == ResolvedModel3D {
        self.init(.named(name, bundle)) { $0.model ?? ResolvedModel3D(entity: nil) }
    }

    public nonisolated init<Model: View, Placeholder: View>(
        named name: String, bundle: Bundle? = nil, @ViewBuilder content: @escaping (ResolvedModel3D) -> Model,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) where Content == Model3DPlaceholderContent<Model, Placeholder> {
        self.init(.named(name, bundle)) { Model3DPlaceholderContent(phase: $0, model: content, placeholder: placeholder) }
    }

    public nonisolated init(named name: String, bundle: Bundle? = nil, transaction: Transaction = Transaction(),
                            @ViewBuilder content: @escaping (Model3DPhase) -> Content) {
        self.init(.named(name, bundle), transaction, content: content)
    }

    public nonisolated init(from catalog: Entity.ConfigurationCatalog, configurations: [String: String]? = nil) where Content == ResolvedModel3D {
        self.init(.catalog(catalog, configurations)) { $0.model ?? ResolvedModel3D(entity: nil) }
    }

    public nonisolated init<Model: View, Placeholder: View>(
        from catalog: Entity.ConfigurationCatalog, configurations: [String: String]? = nil,
        @ViewBuilder content: @escaping (ResolvedModel3D) -> Model, @ViewBuilder placeholder: @escaping () -> Placeholder
    ) where Content == Model3DPlaceholderContent<Model, Placeholder> {
        self.init(.catalog(catalog, configurations)) { Model3DPlaceholderContent(phase: $0, model: content, placeholder: placeholder) }
    }

    public nonisolated init(from catalog: Entity.ConfigurationCatalog, configurations: [String: String]? = nil,
                            transaction: Transaction = Transaction(), @ViewBuilder content: @escaping (Model3DPhase) -> Content) {
        self.init(.catalog(catalog, configurations), transaction, content: content)
    }

    public nonisolated init(asset: Model3DAsset) where Content == ResolvedModel3D {
        self.init(.asset(asset)) { $0.model ?? ResolvedModel3D(entity: nil) }
    }

    public nonisolated init<Model: View>(asset: Model3DAsset, @ViewBuilder content: @escaping (ResolvedModel3D) -> Model)
    where Content == Model3DPlaceholderContent<Model, EmptyView> {
        self.init(.asset(asset)) { Model3DPlaceholderContent(phase: $0, model: content) { EmptyView() } }
    }
}

/// Where a `Model3D`'s comes from.
enum ModelSource {
    case url(URL)
    case named(String, Bundle?)
    case catalog(Entity.ConfigurationCatalog, [String: String]?)
    case asset(Model3DAsset)

    /// What it's loaded again for, when it changes.
    var id: AnyHashable {
        switch self {
        case .url(let url): url
        case .named(let name, let bundle): [name, bundle?.bundlePath ?? ""]
        case .catalog(_, let configurations): configurations ?? [:]
        case .asset(let asset): ObjectIdentifier(asset)
        }
    }

    /// An asset's is loaded already.
    @MainActor var ready: Model3DPhase? {
        if case .asset(let asset) = self { .success(ResolvedModel3D(entity: asset.entity)) } else { nil }
    }

    @MainActor
    func load() async throws -> Entity {
        switch self {
        case .url(let url): try await Entity(contentsOf: url)
        case .named(let name, let bundle): try await Entity(named: name, in: bundle)
        case .catalog(let catalog, let configurations): try await Entity(from: catalog, configurations: configurations)
        case .asset(let asset): asset.entity
        }
    }
}

/// How far a `Model3D`'s loading has got.
public enum Model3DPhase {
    case empty
    case success(ResolvedModel3D)
    case failure(any Error)

    public var model: ResolvedModel3D? {
        if case .success(let model) = self { model } else { nil }
    }

    public var error: (any Error)? {
        if case .failure(let error) = self { error } else { nil }
    }
}

/// A model that's loaded, as a view.
@MainActor
public struct ResolvedModel3D: View {
    let entity: Entity?
    private var isResizable = false

    nonisolated init(entity: Entity?) {
        self.entity = entity
    }

    /// Fits it to the room it's given, rather than showing it as big as it is.
    public func resizable(_ isResizable: Bool = true) -> ResolvedModel3D {
        var changed = self
        changed.isResizable = isResizable
        return changed
    }

    public var body: some View {
        if let entity { Shown(entity: entity, isResizable: isResizable).id(entity.id) }
    }

    private struct Shown: View {
        let entity: Entity
        let isResizable: Bool
        @State private var model = RealityViewModel()

        var body: some View {
            let bounds = entity.visualBounds(recursive: true, relativeTo: nil)
            let size = bounds.isEmpty ? SIMD3<Float>(0, 0, 0) : bounds.extents
            let points = CGSize(width: CGFloat(size.x) * pointsPerMetre, height: CGFloat(size.y) * pointsPerMetre)
            GeometryReader { geometry in
                let fit = isResizable && points.width > 0 && points.height > 0
                    ? min(geometry.size.width / points.width, geometry.size.height / points.height) : 1
                // Its front's as big as it should be, and the rest as far behind it as it is.
                let _ = model.look(at: bounds.isEmpty ? .zero : bounds.center + SIMD3(0, 0, size.z / 2), points: pointsPerMetre * max(fit, 1e-4),
                                   height: geometry.size.height)
                RealityViewHost(model: model, isReady: true, update: nil, geometry: geometry, layout: .flexible)
            }
            .frame(width: isResizable ? nil : points.width, height: isResizable ? nil : points.height)
            .aspectRatio(isResizable && points.height > 0 ? points.width / points.height : nil, contentMode: .fit)
            .onAppear { if entity.scene !== model.view.scene { model.view.scene.addRoot(entity) } }
        }
    }
}

/// A `Model3D`'s model, or its placeholder until there is one.
@MainActor
public struct Model3DPlaceholderContent<Model: View, Placeholder: View>: View {
    private nonisolated(unsafe) let phase: Model3DPhase
    private nonisolated(unsafe) let model: (ResolvedModel3D) -> Model
    private nonisolated(unsafe) let placeholder: () -> Placeholder

    nonisolated init(phase: Model3DPhase, model: @escaping (ResolvedModel3D) -> Model, placeholder: @escaping () -> Placeholder) {
        self.phase = phase
        self.model = model
        self.placeholder = placeholder
    }

    public var body: some View {
        if let found = phase.model { model(found) } else { placeholder() }
    }
}

/// A model loaded for `Model3D`s, whose animations can be played, as RealityKit's `Model3DAsset`.
@MainActor
@Observable
public class Model3DAsset {

    /// An animation of the model's.
    public struct EntityAnimation: Identifiable, Hashable {
        public typealias ID = ObjectIdentifier

        public let id: ObjectIdentifier
        /// The name of the entity it's stored in, and its own after a slash.
        public let path: String
        let entity: Entity
        let resource: AnimationResource

        public static func == (lhs: EntityAnimation, rhs: EntityAnimation) -> Bool { lhs.id == rhs.id }
        public func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    @ObservationIgnored let entity: Entity

    public let availableAnimations: [EntityAnimation]

    /// What's playing the selected animation.
    public private(set) var animationPlaybackController: AnimationPlaybackController?

    /// The one that plays, over and over; nil for none.
    public var selectedAnimation: EntityAnimation? {
        didSet {
            guard selectedAnimation != oldValue else { return }
            animationPlaybackController?.stop()
            // It plays once its entity's in a scene, where a Model3D puts it.
            animationPlaybackController = selectedAnimation.map { $0.entity.playAnimation($0.resource.repeat()) }
        }
    }

    public init(named name: String, in bundle: Bundle? = nil) async throws {
        entity = try await Entity(named: name, in: bundle)
        availableAnimations = Self.animations(of: entity)
    }

    public init(url: URL) async throws {
        entity = try await Entity(contentsOf: url)
        availableAnimations = Self.animations(of: entity)
    }

    private static func animations(of entity: Entity) -> [EntityAnimation] {
        entity.availableAnimations.map { EntityAnimation(id: ObjectIdentifier($0), path: "\(entity.name)/\($0.name ?? "")", entity: entity, resource: $0) }
            + entity.children.flatMap { animations(of: $0) }
    }
}
#endif

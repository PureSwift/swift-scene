import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality
#if canImport(CoreGraphics)
public import CoreGraphics
#endif
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKit
#elseif canImport(UIKit)
public import UIKit
#endif

/// Text on a panel at an entity, as RealityKit's `TextComponent`, facing the entity's z. Sizes are points, 72 to a metre
/// here, as `MeshResource(extruding:)` takes them. It's drawn in its first run's font and colour.
public struct TextComponent: Component {

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    public typealias EdgeInsets = NSEdgeInsets
    #elseif canImport(UIKit)
    public typealias EdgeInsets = UIEdgeInsets
    #else
    public struct EdgeInsets: Hashable, Sendable {
        public var top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat
        public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
            (self.top, self.left, self.bottom, self.right) = (top, left, bottom, right)
        }
    }
    #endif

    public var text: AttributedString?
    /// The panel's, centred on the entity.
    public var size = CGSize.zero
    /// What's kept clear of text at its edges.
    public var edgeInsets = EdgeInsets()
    public var cornerRadius: Float = 0
    /// The panel's colour; nil for text alone.
    public var backgroundColor: RealityCGColor?

    public init() {
        _ = Self.drawing
    }

    /// Has the engine draw it, once.
    private static let drawing: Void = {
        MainActor.assumeIsolated {
            Entity.componentDrawings.append { $0.components[TextComponent.self]?.model(of: $0) }
        }
    }()

    /// An entity's model, kept until its component's changed.
    private final class Made {
        weak var entity: Entity?
        let component: TextComponent
        let model: ModelComponent?

        init(_ entity: Entity, _ component: TextComponent, _ model: ModelComponent?) {
            self.entity = entity
            self.component = component
            self.model = model
        }
    }

    @MainActor private static var made: [ObjectIdentifier: Made] = [:]

    @MainActor
    private func model(of entity: Entity) -> ModelComponent? {
        if let made = Self.made[ObjectIdentifier(entity)], made.entity === entity, made.component.looks(like: self) { return made.model }
        let model = makeModel()
        Self.made = Self.made.filter { $0.value.entity != nil }
        Self.made[ObjectIdentifier(entity)] = Made(entity, self, model)
        return model
    }

    private var insets: [CGFloat] { [edgeInsets.top, edgeInsets.left, edgeInsets.bottom, edgeInsets.right] }

    private func looks(like other: TextComponent) -> Bool {
        text == other.text && size == other.size && insets == other.insets && cornerRadius == other.cornerRadius && backgroundColor == other.backgroundColor
    }

    private var textColor: RealityColor {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        text?.runs.first?.appKit.foregroundColor ?? .white
        #elseif canImport(UIKit)
        text?.runs.first?.uiKit.foregroundColor ?? .white
        #else
        .white
        #endif
    }

    /// The panel, and its text a millimetre off it.
    @MainActor
    func makeModel() -> ModelComponent? {
        let scale: Float = 1 / 72
        var contents = MeshResource.Contents(), materials: [any SceneReality.Material] = []
        func add(_ name: String, _ mesh: MeshResource, _ material: UnlitMaterial, z: Float) {
            for var model in mesh.contents.models {
                model.id = name
                model.parts = MeshPartCollection(model.parts.map { part in
                    var part = part
                    part.materialIndex = materials.count
                    return part
                })
                contents.models.insert(model)
                contents.instances.insert(.init(id: name, model: name, at: Transform(translation: SIMD3(0, 0, z)).matrix))
            }
            materials.append(material)
        }
        if let backgroundColor, size.width > 0, size.height > 0 {
            let width = Float(size.width) * scale, height = Float(size.height) * scale
            let panel = MeshResource.generatePlane(width: width, height: height, cornerRadius: min(cornerRadius * scale, min(width, height) / 2))
            #if canImport(AppKit) && !targetEnvironment(macCatalyst)
            let color = RealityColor(cgColor: backgroundColor) ?? .clear
            #elseif canImport(UIKit)
            let color = RealityColor(cgColor: backgroundColor)
            #else
            let color = backgroundColor
            #endif
            var material = UnlitMaterial(color: color)
            if backgroundColor.alpha < 1 { material.blending = .transparent(opacity: .init(floatLiteral: Float(backgroundColor.alpha))) }
            add("Panel", panel, material, z: 0)
        }
        let frame = CGRect(x: edgeInsets.left - size.width / 2, y: edgeInsets.bottom - size.height / 2,
                           width: size.width - edgeInsets.left - edgeInsets.right, height: size.height - edgeInsets.top - edgeInsets.bottom)
        if frame.width > 0, frame.height > 0, let layout = text?.layout(frame: frame), !layout.glyphs.isEmpty {
            add("Text", MeshResource(mesh: TextMesh.extrude(layout, depth: 0)), UnlitMaterial(color: textColor), z: 0.001)
        }
        guard !materials.isEmpty, let mesh = try? MeshResource(from: contents) else { return nil }
        return ModelComponent(mesh: mesh, materials: materials)
    }
}

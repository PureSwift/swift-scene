#if (canImport(ImageIO) && canImport(Darwin))
public import Foundation
public import ImageIO
import SceneCore

/// Shows an image on a screen of its own at an entity, as RealityKit's `ImagePresentationComponent`. It's flat: spatial
/// modes need a headset, so they aren't among the available ones.
public struct ImagePresentationComponent: Component {

    public struct ViewingMode: Hashable, Sendable {
        let name: String
        public static let mono = ViewingMode(name: "mono")
        public static let spatialStereo = ViewingMode(name: "spatialStereo")
        public static let spatialStereoImmersive = ViewingMode(name: "spatialStereoImmersive")
        public static let spatial3D = ViewingMode(name: "spatial3D")
        public static let spatial3DImmersive = ViewingMode(name: "spatial3DImmersive")
    }

    /// An image with depth made for it. None can be made here: it's shown flat.
    public class Spatial3DImage {
        let image: TextureResource

        public init(imageSource: CGImageSource) async throws {
            image = try await ImagePresentationComponent.texture(of: imageSource)
        }

        public convenience init(contentsOf url: URL) async throws {
            try await self.init(imageSource: ImagePresentationComponent.source(at: url))
        }

        /// Throws: depth needs a headset's models.
        nonisolated(nonsending) public final func generate() async throws {
            throw RealityKitError.unsupported("This device can't generate spatial images.")
        }
    }

    let image: TextureResource

    /// In metres, in the entity's space.
    public var screenHeight: Float = 1

    /// Kept: only `mono` can be shown.
    public var desiredViewingMode = ViewingMode.mono

    public init(imageSource: CGImageSource) async throws {
        image = try await Self.texture(of: imageSource)
    }

    public init(contentsOf url: URL) async throws {
        try await self.init(imageSource: Self.source(at: url))
    }

    public init(spatial3DImage: Spatial3DImage) {
        image = spatial3DImage.image
    }

    public var viewingMode: ViewingMode { .mono }

    public var availableViewingModes: Set<ViewingMode> { [.mono] }

    public static func supportedViewingModes(for imageSource: CGImageSource) -> Set<ViewingMode> {
        CGImageSourceGetCount(imageSource) > 0 ? [.mono] : []
    }

    public static func supportedViewingModes(for spatial3DImage: Spatial3DImage) -> Set<ViewingMode> { [.mono] }

    /// Width over height; nil for a mode that isn't available.
    public func aspectRatio(for viewingMode: ViewingMode) -> Float? {
        viewingMode == .mono ? Float(image.width) / Float(max(image.height, 1)) : nil
    }

    /// The image's size in pixels.
    public var screenImageDimension: SIMD2<Float> { SIMD2(Float(image.width), Float(image.height)) }

    public var presentationScreenSize: SIMD2<Float> { SIMD2(screenHeight * (aspectRatio(for: .mono) ?? 1), screenHeight) }

    private static func source(at url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw RealityKitError.resourceNotFound(url.lastPathComponent) }
        return source
    }

    private static func texture(of source: CGImageSource) async throws -> TextureResource {
        guard let image = CGImageSourceCreateImageAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) else {
            throw RealityKitError.unreadable("There's no image in the source.")
        }
        // As a photo's to be seen, the way up it was taken.
        let properties = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any]
        let turned = (properties?[kCGImagePropertyOrientation] as? UInt32).map { $0 != 1 } ?? false
        let size = max(image.width, image.height)
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: size] as [CFString: Any]
        let upright = turned ? CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary) : nil
        return try await TextureResource(image: upright ?? image, options: .init(semantic: .color))
    }

    /// Its screen.
    @MainActor
    func model(of entity: Entity) -> ModelComponent {
        let size = presentationScreenSize
        let screen: Entity.VideoScreen
        if let known = entity.imageScreen, known.size == size { screen = known } else {
            screen = .init(size: size, mesh: .generatePlane(width: size.x, height: size.y))
            entity.imageScreen = screen
        }
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: .white, texture: .init(image))
        return ModelComponent(mesh: screen.mesh, materials: [material])
    }
}

/// What happens to an image's viewing mode, as RealityKit's `ImagePresentationEvents`. Not sent here: it's always mono.
public enum ImagePresentationEvents {

    public struct TransitionStarted: Event, Sendable {
        public let currentViewingMode: ImagePresentationComponent.ViewingMode
        public let targetViewingMode: ImagePresentationComponent.ViewingMode
    }

    public struct TransitionCompleted: Event, Sendable {
        public let previousViewingMode: ImagePresentationComponent.ViewingMode
        public let currentViewingMode: ImagePresentationComponent.ViewingMode
    }
}
#endif

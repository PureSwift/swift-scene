import Foundation
import SceneCore

/// A colour a material property, light or background can hold, as SceneKit takes a `UIColor`, `NSColor` or
/// `CGColor`. Conform your platform's colour type: swift-scene does not depend on one.
public protocol SCNColorContents {

    /// Red, green, blue and alpha, 0 to 1, in sRGB and not premultiplied.
    var scnColorComponents: SIMD4<Float> { get }
}

/// An image a material property, background or lighting environment can hold, as SceneKit takes a `UIImage` or
/// `CGImage`. Conform your platform's image type: swift-scene does not depend on one.
public protocol SCNImageContents {

    /// The image's pixels, rows from the top; nil when it has none.
    var scnImageBuffer: ImageBuffer? { get }
}

extension ImageBuffer: SCNImageContents {

    public var scnImageBuffer: ImageBuffer? { self }
}

/// A colour's sRGB value as linear, which is what swift-scene's materials and lights hold.
func linear(_ srgb: Float) -> Float {
    srgb <= 0.04045 ? srgb / 12.92 : Float(pow((Double(srgb) + 0.055) / 1.055, 2.4))
}

func linear(_ rgba: SIMD4<Float>) -> SIMD4<Float> {
    SIMD4(linear(rgba.x), linear(rgba.y), linear(rgba.z), rgba.w)
}

/// What a SceneKit `contents` value is to swift-scene's renderer.
///
/// - Numbers (`Double`, `Float`, `CGFloat`, `Int`, `NSNumber`) are scalars.
/// - `SCNColorContents` values and `SIMD4<Float>`/`SIMD3<Float>` are sRGB colours.
/// - `SCNImageContents` values are images; a `String` names an image file or resource; a `URL` is a file.
/// - Anything else draws as nothing.
func materialContents(_ value: Any?) -> MaterialContents {
    guard let value else { return .none }
    switch value {
    case let number as Double: return .scalar(Float(number))
    case let number as Float: return .scalar(number)
    case let number as CGFloat: return .scalar(Float(number))
    case let number as Int: return .scalar(Float(number))
    case let number as NSNumber: return .scalar(number.floatValue)
    case let color as any SCNColorContents: return .color(linear(color.scnColorComponents))
    case let rgba as SIMD4<Float>: return .color(linear(rgba))
    case let rgb as SIMD3<Float>: return .color(linear(SIMD4(rgb, 1)))
    case let image as any SCNImageContents: return image.scnImageBuffer.map { .texture(.image($0)) } ?? .none
    case let url as URL: return .texture(.path(url.path))
    case let name as String: return .texture(.named(name))
    default: return .none
    }
}

/// A linear colour for a light or background: what `materialContents` makes of the value, white when it isn't a colour.
func linearColor(_ value: Any?) -> SIMD4<Float>? {
    switch materialContents(value) {
    case .color(let color): color
    case .scalar(let value): SIMD4(value, value, value, 1)
    case .none, .texture: nil
    }
}

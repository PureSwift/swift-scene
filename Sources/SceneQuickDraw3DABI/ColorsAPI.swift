// QD3DShader.h: the color utilities, as Apple's "Color Utilities" chapter gives them.
//
// Each writes its result and returns the pointer it was given, which may be one of the inputs. QuickDraw 3D 1.6
// has only `Q3ColorARGB_Set` of the ARGB functions; the rest are Quesa's.

import CQuickDraw3D
import SceneQuickDraw3D

@c @implementation
public func Q3ColorARGB_Set(_ color: UnsafeMutablePointer<TQ3ColorARGB>, _ a: Float, _ r: Float, _ g: Float, _ b: Float) -> UnsafeMutablePointer<TQ3ColorARGB> {
    Q3ErrorManager.bottleneck()
    return store(TQ3ColorARGB(a: a, r: r, g: g, b: b), in: color)
}

@c @implementation
public func Q3ColorRGB_Set(_ color: UnsafeMutablePointer<TQ3ColorRGB>, _ r: Float, _ g: Float, _ b: Float) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    return store(TQ3ColorRGB(r: r, g: g, b: b), in: color)
}

@c @implementation
public func Q3ColorRGB_Add(_ c1: UnsafePointer<TQ3ColorRGB>, _ c2: UnsafePointer<TQ3ColorRGB>, _ result: UnsafeMutablePointer<TQ3ColorRGB>) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    return store(TQ3ColorRGB(c1.pointee.q3 + c2.pointee.q3), in: result)
}

/// c1 minus c2.
@c @implementation
public func Q3ColorRGB_Subtract(_ c1: UnsafePointer<TQ3ColorRGB>, _ c2: UnsafePointer<TQ3ColorRGB>, _ result: UnsafeMutablePointer<TQ3ColorRGB>) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    return store(TQ3ColorRGB(c1.pointee.q3 - c2.pointee.q3), in: result)
}

@c @implementation
public func Q3ColorRGB_Scale(_ color: UnsafePointer<TQ3ColorRGB>, _ scale: Float, _ result: UnsafeMutablePointer<TQ3ColorRGB>) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    return store(TQ3ColorRGB(color.pointee.q3 * scale), in: result)
}

/// Each component within 0 to 1.
@c @implementation
public func Q3ColorRGB_Clamp(_ color: UnsafePointer<TQ3ColorRGB>, _ result: UnsafeMutablePointer<TQ3ColorRGB>) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    let c = color.pointee
    return store(TQ3ColorRGB(r: min(max(c.r, 0), 1), g: min(max(c.g, 0), 1), b: min(max(c.b, 0), 1)), in: result)
}

/// first + (last − first) × alpha.
@c @implementation
public func Q3ColorRGB_Lerp(_ first: UnsafePointer<TQ3ColorRGB>, _ last: UnsafePointer<TQ3ColorRGB>, _ alpha: Float, _ result: UnsafeMutablePointer<TQ3ColorRGB>) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    let a = first.pointee.q3, b = last.pointee.q3
    return store(TQ3ColorRGB(a + (b - a) * alpha), in: result)
}

/// Adds src to result, which isn't clamped.
@c @implementation
public func Q3ColorRGB_Accumulate(_ src: UnsafePointer<TQ3ColorRGB>, _ result: UnsafeMutablePointer<TQ3ColorRGB>) -> UnsafeMutablePointer<TQ3ColorRGB> {
    Q3ErrorManager.bottleneck()
    return store(TQ3ColorRGB(result.pointee.q3 + src.pointee.q3), in: result)
}

/// 0.30078125 r + 0.58984375 g + 0.109375 b, the weights Apple's documentation gives.
@c @implementation
public func Q3ColorRGB_Luminance(_ color: UnsafePointer<TQ3ColorRGB>, _ luminance: UnsafeMutablePointer<Float>) -> UnsafeMutablePointer<Float> {
    Q3ErrorManager.bottleneck()
    let c = color.pointee
    return store(0.30078125 * c.r + 0.58984375 * c.g + 0.109375 * c.b, in: luminance)
}

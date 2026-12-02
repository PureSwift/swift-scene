// QD3DStyle.h: styles, retained and immediate.

import CQuickDraw3D
import SceneQuickDraw3D

/// A C enumeration's value as the engine's: `kQ3ErrorParameterOutOfRange` for one it doesn't have.
func enumValue<E: RawRepresentable>(_ raw: E.RawValue) throws(Q3Error) -> E {
    guard let value = E(rawValue: raw) else { throw .parameterOutOfRange }
    return value
}

private func newStyle(_ value: () throws(Q3Error) -> Q3Style.Value) -> TQ3StyleObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3StyleObject? in handle(Q3Style(try value())) }
}

private func submitStyle(_ view: TQ3ViewObject, _ value: () throws(Q3Error) -> Q3Style.Value) -> TQ3Status {
    submit(to: view) { () throws(Q3Error) in Q3Style(try value()) }
}

/// Reads a style's value, after checking the style is of the type the function takes.
private func getStyle(_ style: TQ3StyleObject, _ type: Q3ObjectType, _ read: (Q3Style.Value) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in read(try object(style, as: Q3Style.self, leaf: type).value) }
}

private func setStyle(_ style: TQ3StyleObject, _ type: Q3ObjectType,
                      _ value: () throws(Q3Error) -> Q3Style.Value) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(style, as: Q3Style.self, leaf: type).value = try value() }
}

@c @implementation
public func Q3Style_GetType(_ style: TQ3StyleObject) -> TQ3ObjectType {
    subtype(of: style, below: .style)
}

@c @implementation
public func Q3Style_Submit(_ style: TQ3StyleObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(style, view)
}

// MARK: - Subdivision

extension Q3SubdivisionStyle {
    init(_ data: TQ3SubdivisionStyleData) throws(Q3Error) {
        self.init(method: try enumValue(data.method.rawValue), c1: data.c1, c2: data.c2)
    }
}

extension TQ3SubdivisionStyleData {
    init(_ style: Q3SubdivisionStyle) {
        self.init(method: TQ3SubdivisionMethod(rawValue: style.method.rawValue), c1: style.c1, c2: style.c2)
    }
}

@c @implementation
public func Q3SubdivisionStyle_New(_ data: UnsafePointer<TQ3SubdivisionStyleData>) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .subdivision(try Q3SubdivisionStyle(data.pointee)) }
}

@c @implementation
public func Q3SubdivisionStyle_Submit(_ data: UnsafePointer<TQ3SubdivisionStyleData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .subdivision(try Q3SubdivisionStyle(data.pointee)) }
}

@c @implementation
public func Q3SubdivisionStyle_SetData(_ subdiv: TQ3StyleObject, _ data: UnsafePointer<TQ3SubdivisionStyleData>) -> TQ3Status {
    setStyle(subdiv, .subdivisionStyle) { () throws(Q3Error) in .subdivision(try Q3SubdivisionStyle(data.pointee)) }
}

@c @implementation
public func Q3SubdivisionStyle_GetData(_ subdiv: TQ3StyleObject, _ data: UnsafeMutablePointer<TQ3SubdivisionStyleData>) -> TQ3Status {
    getStyle(subdiv, .subdivisionStyle) { if case .subdivision(let style) = $0 { data.pointee = TQ3SubdivisionStyleData(style) } }
}

// MARK: - Pick ID

@c @implementation
public func Q3PickIDStyle_New(_ id: TQ3Uns32) -> TQ3StyleObject? {
    newStyle { .pickID(id) }
}

@c @implementation
public func Q3PickIDStyle_Submit(_ id: TQ3Uns32, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { .pickID(id) }
}

@c @implementation
public func Q3PickIDStyle_Get(_ pickIDObject: TQ3StyleObject, _ id: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    getStyle(pickIDObject, .pickIDStyle) { if case .pickID(let value) = $0 { id.pointee = value } }
}

@c @implementation
public func Q3PickIDStyle_Set(_ pickIDObject: TQ3StyleObject, _ id: TQ3Uns32) -> TQ3Status {
    setStyle(pickIDObject, .pickIDStyle) { .pickID(id) }
}

// MARK: - Pick parts

@c @implementation
public func Q3PickPartsStyle_New(_ parts: TQ3PickParts) -> TQ3StyleObject? {
    newStyle { .pickParts(parts) }
}

@c @implementation
public func Q3PickPartsStyle_Submit(_ parts: TQ3PickParts, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { .pickParts(parts) }
}

@c @implementation
public func Q3PickPartsStyle_Get(_ pickPartsObject: TQ3StyleObject, _ parts: UnsafeMutablePointer<TQ3PickParts>) -> TQ3Status {
    getStyle(pickPartsObject, .pickPartsStyle) { if case .pickParts(let value) = $0 { parts.pointee = value } }
}

@c @implementation
public func Q3PickPartsStyle_Set(_ pickPartsObject: TQ3StyleObject, _ parts: TQ3PickParts) -> TQ3Status {
    setStyle(pickPartsObject, .pickPartsStyle) { .pickParts(parts) }
}

// MARK: - Receive shadows

@c @implementation
public func Q3ReceiveShadowsStyle_New(_ receiveShadows: TQ3Boolean) -> TQ3StyleObject? {
    newStyle { .receiveShadows(receiveShadows.isTrue) }
}

@c @implementation
public func Q3ReceiveShadowsStyle_Submit(_ receiveShadows: TQ3Boolean, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { .receiveShadows(receiveShadows.isTrue) }
}

@c @implementation
public func Q3ReceiveShadowsStyle_Get(_ styleObject: TQ3StyleObject, _ receiveShadows: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    getStyle(styleObject, .receiveShadowsStyle) { if case .receiveShadows(let on) = $0 { receiveShadows.pointee = TQ3Boolean(on) } }
}

@c @implementation
public func Q3ReceiveShadowsStyle_Set(_ styleObject: TQ3StyleObject, _ receiveShadows: TQ3Boolean) -> TQ3Status {
    setStyle(styleObject, .receiveShadowsStyle) { .receiveShadows(receiveShadows.isTrue) }
}

// MARK: - Fill

@c @implementation
public func Q3FillStyle_New(_ fillStyle: TQ3FillStyle) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .fill(try enumValue(fillStyle.rawValue)) }
}

@c @implementation
public func Q3FillStyle_Submit(_ fillStyle: TQ3FillStyle, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .fill(try enumValue(fillStyle.rawValue)) }
}

@c @implementation
public func Q3FillStyle_Get(_ styleObject: TQ3StyleObject, _ fillStyle: UnsafeMutablePointer<TQ3FillStyle>) -> TQ3Status {
    getStyle(styleObject, .fillStyle) { if case .fill(let value) = $0 { fillStyle.pointee = TQ3FillStyle(rawValue: value.rawValue) } }
}

@c @implementation
public func Q3FillStyle_Set(_ styleObject: TQ3StyleObject, _ fillStyle: TQ3FillStyle) -> TQ3Status {
    setStyle(styleObject, .fillStyle) { () throws(Q3Error) in .fill(try enumValue(fillStyle.rawValue)) }
}

// MARK: - Backfacing

/// QuickDraw 3D's backfacing styles: Quesa's remove-front is refused.
private func backfacing(_ style: TQ3BackfacingStyle) throws(Q3Error) -> Q3BackfacingStyle {
    let value: Q3BackfacingStyle = try enumValue(style.rawValue)
    guard value != .removeFront else { throw .parameterOutOfRange }
    return value
}

@c @implementation
public func Q3BackfacingStyle_New(_ backfacingStyle: TQ3BackfacingStyle) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .backfacing(try backfacing(backfacingStyle)) }
}

@c @implementation
public func Q3BackfacingStyle_Submit(_ backfacingStyle: TQ3BackfacingStyle, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .backfacing(try backfacing(backfacingStyle)) }
}

@c @implementation
public func Q3BackfacingStyle_Get(_ backfacingObject: TQ3StyleObject,
                                  _ backfacingStyle: UnsafeMutablePointer<TQ3BackfacingStyle>) -> TQ3Status {
    getStyle(backfacingObject, .backfacingStyle) {
        if case .backfacing(let value) = $0 { backfacingStyle.pointee = TQ3BackfacingStyle(rawValue: value.rawValue) }
    }
}

@c @implementation
public func Q3BackfacingStyle_Set(_ backfacingObject: TQ3StyleObject, _ backfacingStyle: TQ3BackfacingStyle) -> TQ3Status {
    setStyle(backfacingObject, .backfacingStyle) { () throws(Q3Error) in .backfacing(try backfacing(backfacingStyle)) }
}

// MARK: - Interpolation

@c @implementation
public func Q3InterpolationStyle_New(_ interpolationStyle: TQ3InterpolationStyle) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .interpolation(try enumValue(interpolationStyle.rawValue)) }
}

@c @implementation
public func Q3InterpolationStyle_Submit(_ interpolationStyle: TQ3InterpolationStyle, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .interpolation(try enumValue(interpolationStyle.rawValue)) }
}

@c @implementation
public func Q3InterpolationStyle_Get(_ interpolationObject: TQ3StyleObject,
                                     _ interpolationStyle: UnsafeMutablePointer<TQ3InterpolationStyle>) -> TQ3Status {
    getStyle(interpolationObject, .interpolationStyle) {
        if case .interpolation(let value) = $0 { interpolationStyle.pointee = TQ3InterpolationStyle(rawValue: value.rawValue) }
    }
}

@c @implementation
public func Q3InterpolationStyle_Set(_ interpolationObject: TQ3StyleObject,
                                     _ interpolationStyle: TQ3InterpolationStyle) -> TQ3Status {
    setStyle(interpolationObject, .interpolationStyle) { () throws(Q3Error) in
        .interpolation(try enumValue(interpolationStyle.rawValue))
    }
}

// MARK: - Highlight

private func highlightSet(_ handle: TQ3AttributeSet) throws(Q3Error) -> Q3Style.Value {
    .highlight(try object(handle, as: Q3AttributeSet.self))
}

@c @implementation
public func Q3HighlightStyle_New(_ highlightAttribute: TQ3AttributeSet) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in try highlightSet(highlightAttribute) }
}

@c @implementation
public func Q3HighlightStyle_Submit(_ highlightAttribute: TQ3AttributeSet, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in try highlightSet(highlightAttribute) }
}

/// Writes the style's attribute set with a reference the caller disposes of.
@c @implementation
public func Q3HighlightStyle_Get(_ highlight: TQ3StyleObject,
                                 _ highlightAttribute: UnsafeMutablePointer<TQ3AttributeSet>) -> TQ3Status {
    getStyle(highlight, .highlightStyle) {
        guard case .highlight(let set) = $0 else { return }
        UnsafeMutableRawPointer(highlightAttribute).storeBytes(of: set.map(reference), as: OpaquePointer?.self)
    }
}

@c @implementation
public func Q3HighlightStyle_Set(_ highlight: TQ3StyleObject, _ highlightAttribute: TQ3AttributeSet) -> TQ3Status {
    setStyle(highlight, .highlightStyle) { () throws(Q3Error) in try highlightSet(highlightAttribute) }
}

// MARK: - Orientation

@c @implementation
public func Q3OrientationStyle_New(_ frontFacingDirection: TQ3OrientationStyle) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .orientation(try enumValue(frontFacingDirection.rawValue)) }
}

@c @implementation
public func Q3OrientationStyle_Submit(_ frontFacingDirection: TQ3OrientationStyle, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .orientation(try enumValue(frontFacingDirection.rawValue)) }
}

@c @implementation
public func Q3OrientationStyle_Get(_ frontFacingDirectionObject: TQ3StyleObject,
                                   _ frontFacingDirection: UnsafeMutablePointer<TQ3OrientationStyle>) -> TQ3Status {
    getStyle(frontFacingDirectionObject, .orientationStyle) {
        if case .orientation(let value) = $0 { frontFacingDirection.pointee = TQ3OrientationStyle(rawValue: value.rawValue) }
    }
}

@c @implementation
public func Q3OrientationStyle_Set(_ frontFacingDirectionObject: TQ3StyleObject,
                                   _ frontFacingDirection: TQ3OrientationStyle) -> TQ3Status {
    setStyle(frontFacingDirectionObject, .orientationStyle) { () throws(Q3Error) in
        .orientation(try enumValue(frontFacingDirection.rawValue))
    }
}

// MARK: - Anti-aliasing

extension Q3AntiAliasStyle {
    /// QuickDraw 3D's modes, edges and filled: Quesa's full-screen mask is refused.
    init(_ data: TQ3AntiAliasStyleData) throws(Q3Error) {
        let modes = TQ3AntiAliasMode(kQ3AntiAliasModeMaskEdges.rawValue | kQ3AntiAliasModeMaskFilled.rawValue)
        guard data.mode & ~modes == 0 else { throw .parameterOutOfRange }
        self.init(isOn: data.state != kQ3Off, mode: data.mode, quality: data.quality)
    }
}

extension TQ3AntiAliasStyleData {
    init(_ style: Q3AntiAliasStyle) {
        self.init(state: style.isOn ? kQ3On : kQ3Off, mode: style.mode, quality: style.quality)
    }
}

@c @implementation
public func Q3AntiAliasStyle_New(_ data: UnsafePointer<TQ3AntiAliasStyleData>) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .antiAlias(try Q3AntiAliasStyle(data.pointee)) }
}

@c @implementation
public func Q3AntiAliasStyle_Submit(_ data: UnsafePointer<TQ3AntiAliasStyleData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .antiAlias(try Q3AntiAliasStyle(data.pointee)) }
}

@c @implementation
public func Q3AntiAliasStyle_GetData(_ styleObject: TQ3StyleObject, _ data: UnsafeMutablePointer<TQ3AntiAliasStyleData>) -> TQ3Status {
    getStyle(styleObject, .antiAliasStyle) { if case .antiAlias(let style) = $0 { data.pointee = TQ3AntiAliasStyleData(style) } }
}

@c @implementation
public func Q3AntiAliasStyle_SetData(_ styleObject: TQ3StyleObject, _ data: UnsafePointer<TQ3AntiAliasStyleData>) -> TQ3Status {
    setStyle(styleObject, .antiAliasStyle) { () throws(Q3Error) in .antiAlias(try Q3AntiAliasStyle(data.pointee)) }
}

// MARK: - Fog

extension Q3FogStyle {
    init(_ data: TQ3FogStyleData) throws(Q3Error) {
        self.init(isOn: data.state != kQ3Off, mode: try enumValue(data.mode.rawValue), fogStart: data.fogStart,
                  fogEnd: data.fogEnd, density: data.density, color: data.color.q3)
    }
}

extension TQ3FogStyleData {
    init(_ style: Q3FogStyle) {
        self.init(state: style.isOn ? kQ3On : kQ3Off, mode: TQ3FogMode(rawValue: style.mode.rawValue),
                  fogStart: style.fogStart, fogEnd: style.fogEnd, density: style.density, color: TQ3ColorARGB(style.color))
    }
}

@c @implementation
public func Q3FogStyle_New(_ data: UnsafePointer<TQ3FogStyleData>) -> TQ3StyleObject? {
    newStyle { () throws(Q3Error) in .fog(try Q3FogStyle(data.pointee)) }
}

@c @implementation
public func Q3FogStyle_Submit(_ data: UnsafePointer<TQ3FogStyleData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitStyle(view) { () throws(Q3Error) in .fog(try Q3FogStyle(data.pointee)) }
}

@c @implementation
public func Q3FogStyle_GetData(_ styleObject: TQ3StyleObject, _ data: UnsafeMutablePointer<TQ3FogStyleData>) -> TQ3Status {
    getStyle(styleObject, .fogStyle) { if case .fog(let style) = $0 { data.pointee = TQ3FogStyleData(style) } }
}

@c @implementation
public func Q3FogStyle_SetData(_ styleObject: TQ3StyleObject, _ data: UnsafePointer<TQ3FogStyleData>) -> TQ3Status {
    setStyle(styleObject, .fogStyle) { () throws(Q3Error) in .fog(try Q3FogStyle(data.pointee)) }
}

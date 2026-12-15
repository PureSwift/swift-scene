// QD3DRenderer.h: renderers, and the interactive renderer's settings.

import CQuickDraw3D
import SceneQuickDraw3D

private func renderer(_ handle: TQ3RendererObject) throws(Q3Error) -> Q3Renderer {
    try object(handle, as: Q3Renderer.self)
}

/// A renderer of one of QuickDraw 3D's types, generic, interactive or wireframe, or of a class the program
/// registered. Quesa's OpenGL, cartoon and hidden line types are refused.
func newRenderer(ofType type: TQ3ObjectType) throws(Q3Error) -> Q3Renderer {
    let type = Q3ObjectType(type)
    if let renderer = try newPluginRenderer(type) { return renderer }
    guard [.genericRenderer, .interactiveRenderer, .wireFrameRenderer].contains(type) else { throw .invalidObjectType }
    return try Q3Renderer.new(ofType: type)
}

// MARK: - Renderers

@c @implementation
public func Q3Renderer_NewFromType(_ rendererObjectType: TQ3ObjectType) -> TQ3RendererObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3RendererObject? in handle(try newRenderer(ofType: rendererObjectType)) }
}

@c @implementation
public func Q3Renderer_GetType(_ renderer: TQ3RendererObject) -> TQ3ObjectType {
    subtype(of: renderer, below: .renderer)
}

@c @implementation
public func Q3Renderer_IsInteractive(_ renderer: TQ3RendererObject) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in TQ3Boolean(try SceneQuickDraw3DABI.renderer(renderer).isInteractive) }
}

/// None of the engine's renderers has a configuration dialog; a plug-in may.
@c @implementation
public func Q3Renderer_HasModalConfigure(_ renderer: TQ3RendererObject) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        let plugin = try SceneQuickDraw3DABI.renderer(renderer) as? CRendererInstance
        return TQ3Boolean(plugin?.method(kQ3XMethodTypeRendererModalConfigure, as: TQ3XRendererModalConfigureMethod.self) != nil)
    }
}

/// Fails without posting an error, as Quesa does for a renderer with no configuration dialog.
@c @implementation
public func Q3Renderer_ModalConfigure(_ renderer: TQ3RendererObject, _ dialogAnchor: TQ3DialogAnchor,
                                      _ cancelled: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        guard let plugin = try SceneQuickDraw3DABI.renderer(renderer) as? CRendererInstance,
              let configure = plugin.method(kQ3XMethodTypeRendererModalConfigure, as: TQ3XRendererModalConfigureMethod.self)
        else { return kQ3Failure }
        return configure(renderer, dialogAnchor, cancelled, plugin.rendererPrivate)
    }
}

/// The bytes the program last set, kept as they were given: with no buffer, only their size, and with one too small
/// for them, a failure. A plug-in with a method for it gives its own.
@c @implementation
public func Q3Renderer_GetConfigurationData(_ renderer: TQ3RendererObject, _ dataBuffer: UnsafeMutablePointer<UInt8>?,
                                            _ bufferSize: TQ3Uns32, _ actualDataSize: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    actualDataSize.pointee = 0
    return attempt { () throws(Q3Error) in
        let target = try SceneQuickDraw3DABI.renderer(renderer)
        if let plugin = target as? CRendererInstance,
           let get = plugin.method(kQ3XMethodTypeRendererGetConfigurationData, as: TQ3XRendererGetConfigurationDataMethod.self) {
            guard get(renderer, dataBuffer, bufferSize, actualDataSize, plugin.rendererPrivate) == kQ3Success else {
                throw Q3ErrorManager.postedError ?? .parameterOutOfRange
            }
            return
        }
        let data = target.configurationData
        actualDataSize.pointee = TQ3Uns32(data.count)
        guard let dataBuffer else { return }
        guard Int(bufferSize) >= data.count else { throw .parameterOutOfRange }
        data.withUnsafeBufferPointer { dataBuffer.update(from: $0.baseAddress!, count: $0.count) }
    }
}

/// Keeps a copy of the bytes, for `Q3Renderer_GetConfigurationData` to give back, or gives them to a plug-in with a
/// method for them.
@c @implementation
public func Q3Renderer_SetConfigurationData(_ renderer: TQ3RendererObject, _ dataBuffer: UnsafeMutablePointer<UInt8>,
                                            _ bufferSize: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let target = try SceneQuickDraw3DABI.renderer(renderer)
        if let plugin = target as? CRendererInstance,
           let set = plugin.method(kQ3XMethodTypeRendererSetConfigurationData, as: TQ3XRendererSetConfigurationDataMethod.self) {
            guard set(renderer, dataBuffer, bufferSize, plugin.rendererPrivate) == kQ3Success else {
                throw Q3ErrorManager.postedError ?? .parameterOutOfRange
            }
            return
        }
        target.configurationData = Array(UnsafeBufferPointer(start: dataBuffer, count: Int(bufferSize)))
    }
}

// MARK: - Interactive renderer settings
//
// Every renderer keeps them, as Quesa's do. The engine draws without RAVE, so they change nothing that's drawn.

@c @implementation
public func Q3InteractiveRenderer_SetCSGEquation(_ renderer: TQ3RendererObject, _ equation: TQ3CSGEquation) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.renderer(renderer).csgEquation = equation.rawValue }
}

@c @implementation
public func Q3InteractiveRenderer_GetCSGEquation(_ renderer: TQ3RendererObject,
                                                 _ equation: UnsafeMutablePointer<TQ3CSGEquation>) -> TQ3Status {
    attempt { () throws(Q3Error) in equation.pointee = TQ3CSGEquation(rawValue: try SceneQuickDraw3DABI.renderer(renderer).csgEquation) }
}

@c @implementation
public func Q3InteractiveRenderer_SetPreferences(_ renderer: TQ3RendererObject, _ vendorID: TQ3RaveVendorID,
                                                 _ engineID: TQ3RaveEngineID) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let renderer = try SceneQuickDraw3DABI.renderer(renderer)
        renderer.raveVendorID = vendorID.rawValue
        renderer.raveEngineID = engineID.rawValue
    }
}

@c @implementation
public func Q3InteractiveRenderer_GetPreferences(_ renderer: TQ3RendererObject, _ vendorID: UnsafeMutablePointer<TQ3RaveVendorID>,
                                                _ engineID: UnsafeMutablePointer<TQ3RaveEngineID>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let renderer = try SceneQuickDraw3DABI.renderer(renderer)
        vendorID.pointee = TQ3RaveVendorID(rawValue: renderer.raveVendorID)
        engineID.pointee = TQ3RaveEngineID(rawValue: renderer.raveEngineID)
    }
}

@c @implementation
public func Q3InteractiveRenderer_SetDoubleBufferBypass(_ renderer: TQ3RendererObject, _ bypass: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.renderer(renderer).doubleBufferBypass = bypass.isTrue }
}

@c @implementation
public func Q3InteractiveRenderer_GetDoubleBufferBypass(_ renderer: TQ3RendererObject, _ bypass: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in bypass.pointee = TQ3Boolean(try SceneQuickDraw3DABI.renderer(renderer).doubleBufferBypass) }
}

@c @implementation
public func Q3InteractiveRenderer_SetRAVEContextHints(_ renderer: TQ3RendererObject, _ RAVEContextHints: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.renderer(renderer).raveContextHints = RAVEContextHints }
}

@c @implementation
public func Q3InteractiveRenderer_GetRAVEContextHints(_ renderer: TQ3RendererObject, _ RAVEContextHints: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in RAVEContextHints.pointee = try SceneQuickDraw3DABI.renderer(renderer).raveContextHints }
}

@c @implementation
public func Q3InteractiveRenderer_SetRAVETextureFilter(_ renderer: TQ3RendererObject, _ raveTextureFilterValue: TQ3TextureFilter) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.renderer(renderer).raveTextureFilter = raveTextureFilterValue.rawValue }
}

@c @implementation
public func Q3InteractiveRenderer_GetRAVETextureFilter(_ renderer: TQ3RendererObject,
                                                       _ raveTextureFilterValue: UnsafeMutablePointer<TQ3TextureFilter>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        raveTextureFilterValue.pointee = TQ3TextureFilter(rawValue: try SceneQuickDraw3DABI.renderer(renderer).raveTextureFilter)
    }
}

/// There are no RAVE draw contexts: the engine draws without RAVE.
@c @implementation
public func Q3InteractiveRenderer_CountRAVEDrawContexts(_ renderer: TQ3RendererObject, _ numRAVEContexts: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        _ = try SceneQuickDraw3DABI.renderer(renderer)
        numRAVEContexts.pointee = 0
    }
}

/// A renderer draws without RAVE, so it has no RAVE draw contexts: the lists are left as they are, and the destroy
/// callback, which runs as a renderer's contexts go, is never called.
@c @implementation
public func Q3InteractiveRenderer_GetRAVEDrawContexts(_ renderer: TQ3RendererObject,
                                                     _ raveDrawContextList: UnsafeMutablePointer<OpaquePointer>,
                                                     _ raveDrawingEnginesList: UnsafeMutablePointer<OpaquePointer>,
                                                     _ numRAVEContexts: UnsafeMutablePointer<TQ3Uns32>,
                                                     _ raveDestroyCallback: TQ3RaveDestroyCallback) -> TQ3Status {
    attempt { () throws(Q3Error) in
        _ = try SceneQuickDraw3DABI.renderer(renderer)
        numRAVEContexts.pointee = 0
    }
}

// MARK: - Renderer classes

/// The name a renderer class shows people, written into the caller's `TQ3ObjectClassNameString`. A plug-in without
/// one leaves it empty, for the program to show its class's name instead.
@c @implementation
public func Q3RendererClass_GetNickNameString(_ rendererClassType: TQ3ObjectType,
                                              _ rendererClassString: UnsafeMutablePointer<CChar>) -> TQ3Status {
    rendererClassString.pointee = 0
    return attempt { () throws(Q3Error) in
        let type = Q3ObjectType(rendererClassType)
        if let plugin = rendererClass(type) {
            guard let get = plugin.method(kQ3XMethodTypeRendererGetNickNameString.rawValue, as: TQ3XRendererGetNickNameStringMethod.self) else { return }
            var size: TQ3Uns32 = 0
            let capacity = Int(kQ3StringMaximumLength)
            let status = rendererClassString.withMemoryRebound(to: UInt8.self, capacity: capacity) { get($0, TQ3Uns32(capacity), &size) }
            guard status == kQ3Success else { throw Q3ErrorManager.postedError ?? .invalidObjectClass }
            // Whether or not the plug-in ended it.
            rendererClassString[min(Int(size), capacity - 1)] = 0
            return
        }
        let name: String
        switch type {
        case .genericRenderer: name = "Generic"
        case .interactiveRenderer: name = "Interactive"
        case .wireFrameRenderer: name = "WireFrame"
        default: throw .invalidObjectType
        }
        for (index, byte) in name.utf8.enumerated() { rendererClassString[index] = CChar(bitPattern: byte) }
        rendererClassString[name.utf8.count] = 0
    }
}

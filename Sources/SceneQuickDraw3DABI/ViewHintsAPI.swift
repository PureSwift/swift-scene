// QD3DIO.h's view hints: how a file suggests its model be viewed, made from a view or read from the file.
//
// The renderer, camera, lights and attribute set the hints hold are handed out with a reference the caller
// disposes of, or NULL when the hints have none. A mask is copied in, and handed out in an image the caller frees
// with `Q3Bitmap_Empty`.

import CQuickDraw3D
import SceneQuickDraw3D

private func viewHints(_ handle: TQ3ViewHintsObject) throws(Q3Error) -> Q3ViewHints {
    try object(handle, as: Q3ViewHints.self)
}

/// The view's renderer, camera, lights and default attributes, and its draw context's clearing.
@c @implementation
public func Q3ViewHints_New(_ view: TQ3ViewObject) -> TQ3ViewHintsObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3ViewHintsObject? in
        handle(Q3ViewHints(view: try object(view, as: Q3View.self)))
    }
}

@c @implementation
public func Q3ViewHints_SetRenderer(_ viewHints: TQ3ViewHintsObject, _ renderer: TQ3RendererObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.viewHints(viewHints).renderer = try object(renderer, as: Q3Renderer.self)
    }
}

@c @implementation
public func Q3ViewHints_GetRenderer(_ viewHints: TQ3ViewHintsObject, _ renderer: UnsafeMutablePointer<TQ3RendererObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in renderer.pointee = try SceneQuickDraw3DABI.viewHints(viewHints).renderer.map(reference) }
}

@c @implementation
public func Q3ViewHints_SetCamera(_ viewHints: TQ3ViewHintsObject, _ camera: TQ3CameraObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.viewHints(viewHints).camera = try object(camera, as: Q3Camera.self)
    }
}

@c @implementation
public func Q3ViewHints_GetCamera(_ viewHints: TQ3ViewHintsObject, _ camera: UnsafeMutablePointer<TQ3CameraObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in camera.pointee = try SceneQuickDraw3DABI.viewHints(viewHints).camera.map(reference) }
}

@c @implementation
public func Q3ViewHints_SetLightGroup(_ viewHints: TQ3ViewHintsObject, _ lightGroup: TQ3GroupObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.viewHints(viewHints).lightGroup = try object(lightGroup, as: Q3LightGroup.self)
    }
}

@c @implementation
public func Q3ViewHints_GetLightGroup(_ viewHints: TQ3ViewHintsObject, _ lightGroup: UnsafeMutablePointer<TQ3GroupObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in lightGroup.pointee = try SceneQuickDraw3DABI.viewHints(viewHints).lightGroup.map(reference) }
}

@c @implementation
public func Q3ViewHints_SetAttributeSet(_ viewHints: TQ3ViewHintsObject, _ attributeSet: TQ3AttributeSet) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.viewHints(viewHints).attributeSet = try object(attributeSet, as: Q3AttributeSet.self)
    }
}

@c @implementation
public func Q3ViewHints_GetAttributeSet(_ viewHints: TQ3ViewHintsObject, _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    attempt { () throws(Q3Error) in attributeSet.pointee = cSet(try SceneQuickDraw3DABI.viewHints(viewHints).attributeSet) }
}

/// Whether the hints' dimensions are to be used.
@c @implementation
public func Q3ViewHints_SetDimensionsState(_ viewHints: TQ3ViewHintsObject, _ isValid: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.viewHints(viewHints).isDimensionsValid = isValid.isTrue }
}

@c @implementation
public func Q3ViewHints_GetDimensionsState(_ viewHints: TQ3ViewHintsObject, _ isValid: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in isValid.pointee = TQ3Boolean(try SceneQuickDraw3DABI.viewHints(viewHints).isDimensionsValid) }
}

@c @implementation
public func Q3ViewHints_SetDimensions(_ viewHints: TQ3ViewHintsObject, _ width: TQ3Uns32, _ height: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let hints = try SceneQuickDraw3DABI.viewHints(viewHints)
        hints.width = width
        hints.height = height
    }
}

@c @implementation
public func Q3ViewHints_GetDimensions(_ viewHints: TQ3ViewHintsObject, _ width: UnsafeMutablePointer<TQ3Uns32>,
                                      _ height: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let hints = try SceneQuickDraw3DABI.viewHints(viewHints)
        width.pointee = hints.width
        height.pointee = hints.height
    }
}

/// Whether the hints' mask is to be used.
@c @implementation
public func Q3ViewHints_SetMaskState(_ viewHints: TQ3ViewHintsObject, _ isValid: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.viewHints(viewHints).isMaskValid = isValid.isTrue }
}

@c @implementation
public func Q3ViewHints_GetMaskState(_ viewHints: TQ3ViewHintsObject, _ isValid: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in isValid.pointee = TQ3Boolean(try SceneQuickDraw3DABI.viewHints(viewHints).isMaskValid) }
}

/// Keeps a copy of the mask's image.
@c @implementation
public func Q3ViewHints_SetMask(_ viewHints: TQ3ViewHintsObject, _ mask: UnsafePointer<TQ3Bitmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.viewHints(viewHints).mask = try Q3Bitmap(mask.pointee) }
}

/// Writes a copy of the mask, which the caller frees with `Q3Bitmap_Empty`; hints with no mask give an empty
/// bitmap, its image NULL.
@c @implementation
public func Q3ViewHints_GetMask(_ viewHints: TQ3ViewHintsObject, _ mask: UnsafeMutablePointer<TQ3Bitmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        if let bitmap = try SceneQuickDraw3DABI.viewHints(viewHints).mask {
            mask.pointee = TQ3Bitmap(bitmap)
        } else {
            zero(mask)
        }
    }
}

@c @implementation
public func Q3ViewHints_SetClearImageMethod(_ viewHints: TQ3ViewHintsObject, _ clearMethod: TQ3DrawContextClearImageMethod) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.viewHints(viewHints).clearImageMethod = try enumValue(clearMethod.rawValue)
    }
}

@c @implementation
public func Q3ViewHints_GetClearImageMethod(_ viewHints: TQ3ViewHintsObject,
                                           _ clearMethod: UnsafeMutablePointer<TQ3DrawContextClearImageMethod>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        clearMethod.pointee = TQ3DrawContextClearImageMethod(rawValue: try SceneQuickDraw3DABI.viewHints(viewHints).clearImageMethod.rawValue)
    }
}

@c @implementation
public func Q3ViewHints_SetClearImageColor(_ viewHints: TQ3ViewHintsObject, _ color: UnsafePointer<TQ3ColorARGB>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.viewHints(viewHints).clearImageColor = color.pointee.q3 }
}

@c @implementation
public func Q3ViewHints_GetClearImageColor(_ viewHints: TQ3ViewHintsObject, _ color: UnsafeMutablePointer<TQ3ColorARGB>) -> TQ3Status {
    attempt { () throws(Q3Error) in color.pointee = TQ3ColorARGB(try SceneQuickDraw3DABI.viewHints(viewHints).clearImageColor) }
}

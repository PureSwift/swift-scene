// QuickDraw 3D's view hints, following Quesa's E3IOData.cpp and Apple's "File Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3ViewHintsObject`: how a file's model would like to be viewed: a renderer, a camera, lights, an attribute set,
/// the image's size, a mask and how to clear it. A file stores them; nothing applies them to a view by itself.
///
/// It holds a reference to each object it's given.
public final class Q3ViewHints: Q3SharedObject {

    /// `Q3ViewHints_SetRenderer`. 3DMF neither writes nor reads it, as Quesa doesn't.
    public var renderer: Q3Renderer? { didSet { exchange(oldValue, renderer) } }
    /// `Q3ViewHints_SetCamera`.
    public var camera: Q3Camera? { didSet { exchange(oldValue, camera) } }
    /// `Q3ViewHints_SetLightGroup`.
    public var lightGroup: Q3LightGroup? { didSet { exchange(oldValue, lightGroup) } }
    /// `Q3ViewHints_SetAttributeSet`.
    public var attributeSet: Q3AttributeSet? { didSet { exchange(oldValue, attributeSet) } }

    /// `Q3ViewHints_SetDimensionsState`: whether `width` and `height` are given.
    public var isDimensionsValid = false { didSet { edited() } }
    /// `Q3ViewHints_SetDimensions`: the image's size, in pixels.
    public var width: UInt32 = 0 { didSet { edited() } }
    public var height: UInt32 = 0 { didSet { edited() } }

    /// `Q3ViewHints_SetMaskState`: whether `mask` is given. 3DMF doesn't carry it, as Quesa doesn't.
    public var isMaskValid = false { didSet { edited() } }
    /// `Q3ViewHints_SetMask`.
    public var mask: Q3Bitmap? { didSet { edited() } }

    /// `Q3ViewHints_SetClearImageMethod`.
    public var clearImageMethod = Q3DrawContextClearImageMethod.none { didSet { edited() } }
    /// `Q3ViewHints_SetClearImageColor`.
    public var clearImageColor = Q3ColorARGB(a: 1, r: 1, g: 1, b: 1) { didSet { edited() } }

    /// `Q3ViewHints_New` with no view, as Quesa makes it: the interactive renderer, and nothing else given.
    public override init() {
        super.init()
        // Observers don't run in a class's own initializer: the hints take the renderer's one reference.
        renderer = Q3InteractiveRenderer()
    }

    /// `Q3ViewHints_New`: the view's renderer, camera, lights and default attributes, and its draw context's
    /// clearing. The view's draw context has no mask, so the mask isn't given.
    public init(view: Q3View) {
        super.init()
        for object: Q3SharedObject? in [view.renderer, view.camera, view.lightGroup, view.defaultAttributeSet] {
            object?.addReference()
        }
        renderer = view.renderer
        camera = view.camera
        lightGroup = view.lightGroup
        attributeSet = view.defaultAttributeSet
        if let data = view.drawContext?.data {
            clearImageMethod = data.clearImageMethod
            clearImageColor = data.clearImageColor
        }
    }

    deinit {
        for object: Q3SharedObject? in [renderer, camera, lightGroup, attributeSet] {
            object?.dispose()
        }
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .viewHints] }

    private func exchange(_ old: Q3SharedObject?, _ new: Q3SharedObject?) {
        guard old !== new else { return }
        new?.addReference()
        old?.dispose()
        edited()
    }

    /// A copy holding its own copies of the renderer, camera, lights and attribute set.
    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3ViewHints()
        copy.renderer = nil
        if let renderer, let duplicate = try renderer.duplicate() as? Q3Renderer {
            copy.renderer = duplicate
            duplicate.dispose()
        }
        if let camera, let duplicate = try camera.duplicate() as? Q3Camera {
            copy.camera = duplicate
            duplicate.dispose()
        }
        if let lightGroup, let duplicate = try lightGroup.duplicate() as? Q3LightGroup {
            copy.lightGroup = duplicate
            duplicate.dispose()
        }
        if let attributeSet, let duplicate = try attributeSet.duplicate() as? Q3AttributeSet {
            copy.attributeSet = duplicate
            duplicate.dispose()
        }
        copy.isDimensionsValid = isDimensionsValid
        copy.width = width
        copy.height = height
        copy.isMaskValid = isMaskValid
        copy.mask = mask
        copy.clearImageMethod = clearImageMethod
        copy.clearImageColor = clearImageColor
        return copy
    }
}

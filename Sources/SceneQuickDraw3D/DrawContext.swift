// QuickDraw 3D's draw contexts, following Quesa's E3DrawContext.cpp and Apple's "Draw Context Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// `TQ3DrawContextClearImageMethod`.
public enum Q3DrawContextClearImageMethod: UInt32, Hashable, Sendable {
    case none = 0
    case withColor = 1
}

/// `TQ3DrawContextData`.
public struct Q3DrawContextData: Hashable, Sendable {
    public var clearImageMethod: Q3DrawContextClearImageMethod
    public var clearImageColor: Q3ColorARGB
    /// The part of the target drawn into, in pixels from the top left, when `paneState` is on. It's kept while
    /// the state is off, as QuickDraw 3D keeps it.
    public var pane: Q3Area
    /// Whether the pane is drawn into rather than all of the target.
    public var paneState: Bool
    /// The pixels of the target drawn into, from its top left, when `maskState` is on: those whose bits are set.
    /// It's kept while the state is off, as the pane is.
    public var mask: Q3Bitmap?
    /// Whether the mask clips what's drawn.
    public var maskState = false
    public var isDoubleBuffered: Bool

    /// A pane, when given, turns the pane state on.
    public init(clearImageMethod: Q3DrawContextClearImageMethod = .withColor,
                clearImageColor: Q3ColorARGB = Q3ColorARGB(a: 1, r: 1, g: 1, b: 1),
                pane: Q3Area? = nil, isDoubleBuffered: Bool = true) {
        self.clearImageMethod = clearImageMethod
        self.clearImageColor = clearImageColor
        self.pane = pane ?? Q3Area(min: .zero, max: .zero)
        self.paneState = pane != nil
        self.isDoubleBuffered = isDoubleBuffered
    }
}

/// `TQ3DrawContextObject`: what a view draws into. Draw contexts can't be duplicated.
open class Q3DrawContext: Q3SharedObject {

    public var data: Q3DrawContextData { didSet { edited() } }

    public init(data: Q3DrawContextData) {
        self.data = data
    }

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .drawContext] }

    /// The target's size in pixels.
    open var size: (width: Int, height: Int) { (0, 0) }

    /// `Q3DrawContext_GetPane`: the pane when its state is on, or the whole target.
    public var pane: Q3Area {
        data.paneState ? data.pane : Q3Area(min: .zero, max: Q3Point2D(Float(size.width), Float(size.height)))
    }

    /// Starts a frame, cleared as the data says.
    open func beginFrame() throws(Q3Error) {}

    /// Records a command into the frame.
    open func encode(_ command: RenderCommand) {}

    /// Has the frame under way drawn with so many samples a pixel, for a renderer that smooths it.
    open func setSampleCount(_ count: Int) {}

    /// Draws the frame.
    open func endFrame() throws(Q3Error) {}

    /// Drops the frame without drawing it, as a cancelled rendering loop does.
    open func cancelFrame() {}

    /// Draws an RGBA image outside any frame, its top left at a point of the window, as a `Q3Viewer` draws its
    /// controls. A context whose pixels can't be written draws nothing.
    open func draw(_ image: ImageBuffer, x: Int, y: Int) throws(Q3Error) {}

    /// `Q3XDrawContext_GetDrawRegion`: where a renderer that draws its own image draws it, or nil when the draw
    /// context has no pixels to give.
    public var drawRegion: Q3DrawRegion? { nil }

    /// Starts a frame a renderer draws itself, into the draw region or by means of its own.
    open func beginRegionFrame() throws(Q3Error) {}

    /// Ends a frame a renderer drew itself.
    open func endRegionFrame() throws(Q3Error) {}

    /// Drops a frame a renderer was drawing itself.
    open func cancelRegionFrame() {}

    /// The target the frame is drawn into, with its clear colour. QuickDraw 3D's colours are drawn as they are,
    /// with no gamma, so the target is in the display color space.
    public var renderTarget: RenderTargetDescriptor {
        let size = size
        let clear = data.clearImageMethod == .withColor
            ? SIMD4(data.clearImageColor.r, data.clearImageColor.g, data.clearImageColor.b, data.clearImageColor.a)
            : nil
        return RenderTargetDescriptor(width: size.width, height: size.height, clearColor: clear, colorSpace: .display)
    }
}

/// A draw context over one of the engine's render backends: the SDL window's OpenGL backend, or the headless one.
public final class Q3BackendDrawContext<Backend: RenderBackend>: Q3DrawContext {

    public let backend: Backend
    public var width: Int { didSet { edited() } }
    public var height: Int { didSet { edited() } }

    private var commands: Backend.CommandBuffer?

    /// The last frame's commands, kept until the next frame starts, for a backend that reads them back.
    public private(set) var lastFrame: Backend.CommandBuffer?

    /// Called with each finished frame before the backend draws it, instead of drawing it, when set: for
    /// backends that read pixels back from a frame (`SDLRenderBackend.snapshot`).
    public var finishFrame: ((Backend, Backend.CommandBuffer) throws -> Void)?

    public init(backend: Backend, width: Int, height: Int, data: Q3DrawContextData = Q3DrawContextData()) {
        self.backend = backend
        self.width = width
        self.height = height
        super.init(data: data)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .drawContext, .genericDrawContext] }

    override public var size: (width: Int, height: Int) { (width, height) }

    override public func beginFrame() throws(Q3Error) {
        do {
            commands = try backend.beginFrame(target: renderTarget)
        } catch {
            throw .drawContextNotSet
        }
    }

    override public func encode(_ command: RenderCommand) {
        commands?.encode(command)
    }

    /// A backend that draws into a window keeps the window's samples.
    override public func setSampleCount(_ count: Int) {
        commands?.target.sampleCount = count
    }

    override public func cancelFrame() {
        commands = nil
    }

    override public func endFrame() throws(Q3Error) {
        guard let frame = commands else { throw .renderingNotStarted }
        commands = nil
        lastFrame = frame
        do {
            if let finishFrame {
                try finishFrame(backend, frame)
            } else {
                try backend.endFrame(frame)
            }
        } catch {
            throw .drawContextNotSet
        }
    }
}

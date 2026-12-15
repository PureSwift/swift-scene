// QuickDraw 3D's styles, following Quesa's E3Style.cpp and Apple's "Style Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3BackfacingStyle`.
public enum Q3BackfacingStyle: UInt32, Hashable, Sendable {
    /// Both sides drawn.
    case both = 0
    /// Faces away from the camera aren't drawn.
    case remove = 1
    /// Both sides drawn, a back face with its normal turned toward the camera.
    case flip = 2
    /// Quesa's: faces toward the camera aren't drawn.
    case removeFront = 3
}

/// `TQ3InterpolationStyle`.
public enum Q3InterpolationStyle: UInt32, Hashable, Sendable {
    /// Flat: one colour a face.
    case none = 0
    case vertex = 1
    case pixel = 2
}

/// `TQ3FillStyle`.
public enum Q3FillStyle: UInt32, Hashable, Sendable {
    case filled = 0
    case edges = 1
    case points = 2
}

/// `TQ3OrientationStyle`: which way round a front face's vertices go, seen from the front.
public enum Q3OrientationStyle: UInt32, Hashable, Sendable {
    case counterClockwise = 0
    case clockwise = 1
}

/// `TQ3SubdivisionStyleData`: how curved surfaces become triangles.
public struct Q3SubdivisionStyle: Hashable, Sendable {

    public enum Method: UInt32, Hashable, Sendable {
        /// `c1` and `c2` segments (or vertices) in u and v.
        case constant = 0
        /// No edge longer than `c1` in world space.
        case worldSpace = 1
        /// No edge longer than `c1` pixels.
        case screenSpace = 2
    }

    public var method: Method
    public var c1: Float
    public var c2: Float

    public init(method: Method, c1: Float, c2: Float = 0) {
        self.method = method
        self.c1 = c1
        self.c2 = c2
    }

    /// QuickDraw 3D's default: twenty pixels in screen space.
    public static let `default` = Q3SubdivisionStyle(method: .screenSpace, c1: 20, c2: 20)
}

/// `TQ3AntiAliasStyleData`.
public struct Q3AntiAliasStyle: Hashable, Sendable {
    public var isOn: Bool
    /// `kQ3AntiAliasModeMaskEdges` (1) and `kQ3AntiAliasModeMaskFilled` (2).
    public var mode: UInt32
    public var quality: Float

    public init(isOn: Bool, mode: UInt32 = 1, quality: Float = 1) {
        self.isOn = isOn
        self.mode = mode
        self.quality = quality
    }

    public static let `default` = Q3AntiAliasStyle(isOn: false)

    /// Whether it smooths surfaces, or else lines and points, which are what surfaces draw as with an edges or points
    /// fill style.
    func smooths(filled: Bool) -> Bool { isOn && mode & (filled ? 2 : 1) != 0 }

    /// The samples a pixel that its quality, from 0 to 1, asks for.
    var sampleCount: Int { quality < 1 / 3 ? 2 : quality < 2 / 3 ? 4 : 8 }
}

/// `TQ3FogStyleData`.
public struct Q3FogStyle: Hashable, Sendable {

    public enum Mode: UInt32, Hashable, Sendable {
        case linear = 0
        case exponential = 1
        case exponentialSquared = 2
        case alpha = 3
    }

    public var isOn: Bool
    public var mode: Mode
    public var fogStart: Float
    public var fogEnd: Float
    public var density: Float
    public var color: Q3ColorARGB

    public init(isOn: Bool, mode: Mode = .linear, fogStart: Float = 0, fogEnd: Float = 1, density: Float = 0.5,
                color: Q3ColorARGB = Q3ColorARGB(a: 1, r: 1, g: 1, b: 1)) {
        self.isOn = isOn
        self.mode = mode
        self.fogStart = fogStart
        self.fogEnd = fogEnd
        self.density = density
        self.color = color
    }

    public static let `default` = Q3FogStyle(isOn: false)
}

/// `TQ3StyleObject`: a style, which replaces the view's current style of its type when submitted.
public final class Q3Style: Q3Shape {

    public enum Value {
        case backfacing(Q3BackfacingStyle)
        case interpolation(Q3InterpolationStyle)
        case fill(Q3FillStyle)
        /// The attributes a highlighted surface takes instead of its own.
        case highlight(Q3AttributeSet?)
        case subdivision(Q3SubdivisionStyle)
        case orientation(Q3OrientationStyle)
        case castShadows(Bool)
        case receiveShadows(Bool)
        case pickID(UInt32)
        /// `TQ3PickParts`: object 0, face 1, edge 2, vertex 4.
        case pickParts(UInt32)
        case antiAlias(Q3AntiAliasStyle)
        case fog(Q3FogStyle)
    }

    public var value: Value {
        didSet {
            retain(value)
            release(oldValue)
            edited()
        }
    }

    public init(_ value: Value) {
        self.value = value
        super.init()
        retain(value)
    }

    private func retain(_ value: Value) {
        if case .highlight(let set) = value { set?.addReference() }
    }

    private func release(_ value: Value) {
        if case .highlight(let set) = value { set?.dispose() }
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .style] }

    override public var leafType: Q3ObjectType {
        switch value {
        case .backfacing: .backfacingStyle
        case .interpolation: .interpolationStyle
        case .fill: .fillStyle
        case .highlight: .highlightStyle
        case .subdivision: .subdivisionStyle
        case .orientation: .orientationStyle
        case .castShadows: .castShadowsStyle
        case .receiveShadows: .receiveShadowsStyle
        case .pickID: .pickIDStyle
        case .pickParts: .pickPartsStyle
        case .antiAlias: .antiAliasStyle
        case .fog: .fogStyle
        }
    }

    override public func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || type == leafType }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy: Q3Style
        if case .highlight(let set) = value {
            let duplicateSet = set?.duplicateSet()
            copy = Q3Style(.highlight(duplicateSet))
            duplicateSet?.dispose()
        } else {
            copy = Q3Style(value)
        }
        try copyShape(to: copy)
        return copy
    }

    override public func disposeContents() {
        super.disposeContents()
        release(value)
    }

    override public func submit(to view: Q3View) throws(Q3Error) {
        view.state.apply(value)
    }
}

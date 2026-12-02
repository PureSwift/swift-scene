// QuickDraw 3D's lights, following Quesa's E3Light.cpp and Apple's "Light Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3LightData`.
public struct Q3LightData: Hashable, Sendable {
    public var isOn: Bool
    /// From 0 to 1.
    public var brightness: Float
    public var color: Q3ColorRGB

    public init(isOn: Bool = true, brightness: Float = 1, color: Q3ColorRGB = Q3ColorRGB(1, 1, 1)) {
        self.isOn = isOn
        self.brightness = brightness
        self.color = color
    }
}

/// `TQ3AttenuationType`.
public enum Q3AttenuationType: UInt32, Hashable, Sendable {
    case none = 0
    case inverseDistance = 1
    case inverseDistanceSquared = 2
}

/// `TQ3FallOffType`: how a spot light dims between its hot and outer angles.
public enum Q3FallOffType: UInt32, Hashable, Sendable {
    case none = 0
    case linear = 1
    case exponential = 2
    case cosine = 3
    /// Quesa's.
    case smoothCubic = 4
}

/// `TQ3LightObject`. Lights are in world space: transforms submitted to a view don't move them.
public final class Q3Light: Q3Shape {

    public enum Kind: Hashable, Sendable {
        case ambient
        /// A direction away from the light, which needn't be normalized.
        case directional(direction: Q3Vector3D, castsShadows: Bool)
        case point(location: Q3Point3D, attenuation: Q3AttenuationType, castsShadows: Bool)
        /// Half-angles from the axis, in radians.
        case spot(location: Q3Point3D, direction: Q3Vector3D, hotAngle: Float, outerAngle: Float,
                  fallOff: Q3FallOffType, attenuation: Q3AttenuationType, castsShadows: Bool)
    }

    public var data: Q3LightData { didSet { edited() } }
    public var kind: Kind { didSet { edited() } }

    public init(_ kind: Kind, data: Q3LightData = Q3LightData()) {
        self.kind = kind
        self.data = data
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .light] }

    override public var leafType: Q3ObjectType {
        switch kind {
        case .ambient: .ambientLight
        case .directional: .directionalLight
        case .point: .pointLight
        case .spot: .spotLight
        }
    }

    override public func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || type == leafType }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3Light(kind, data: data)
        try copyShape(to: copy)
        return copy
    }

    /// The lights `Q3View_NewWithDefaults` gives: a dim white ambient light and a white directional light.
    public static func viewDefaults() -> [Q3Light] {
        [
            Q3Light(.ambient, data: Q3LightData(brightness: 0.1)),
            Q3Light(.directional(direction: Q3Vector3D(-1, 0, -1), castsShadows: true)),
        ]
    }
}

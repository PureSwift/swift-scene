import SceneCore

/// A value an entity can keep by name, as RealityKit's `BindableData`.
public protocol BindableData {}

extension Float: BindableData {}
extension Double: BindableData {}
extension Bool: BindableData {}
extension Int: BindableData {}
extension String: BindableData {}
extension SIMD2: BindableData where Scalar == Float {}
extension SIMD3: BindableData where Scalar == Float {}
extension SIMD4: BindableData where Scalar == Float {}
extension Quaternion: BindableData {}
extension Transform: BindableData {}

/// A value, and what an animation shows in its place, as RealityKit's `BindableValue`.
public struct BindableValue<T: BindableData> {

    public var baseValue: T

    /// What an animation played with `separateAnimatedValue` has made of it; nil without one.
    public var animatedValue: T?

    public init(_ value: T, animatedValue: T? = nil) {
        baseValue = value
        self.animatedValue = animatedValue
    }

    /// The animated value if there is one, else the base. Setting it sets the base.
    public var value: T {
        get { animatedValue ?? baseValue }
        set { baseValue = newValue }
    }
}

/// An entity's values by what animations call them, as RealityKit's `BindableValuesReference`.
@MainActor
public struct BindableValuesReference {

    let entity: Entity

    /// The value of a target, or nil where there's none of the type.
    public subscript<T: BindableData>(bindTarget: BindTarget, type: T.Type = T.self) -> BindableValue<T>? {
        get {
            guard let (target, kind) = bindTarget.resolve(from: entity) else { return nil }
            switch kind {
            case .transform: return (target.transform as? T).map { BindableValue($0) }
            case .opacity: return (target.components[OpacityComponent.self]?.opacity as? T).map { BindableValue($0) }
            case .parameter(let name): return target.parameters[name]
            default: return (target.animatedValue(kind) as? T).map { BindableValue($0) }
            }
        }
        nonmutating set {
            guard let (target, kind) = bindTarget.resolve(from: entity) else { return }
            switch kind {
            case .transform:
                if let value = newValue?.baseValue as? Transform { target.transform = value }
            case .opacity:
                target.components[OpacityComponent.self] = (newValue?.baseValue as? Float).map(OpacityComponent.init(opacity:))
            case .parameter(let name):
                let parameters = target.parameters
                parameters[name] = newValue
            case .animatedParameter, .implied, .unsupported: return
            default:
                if let value = newValue?.baseValue { _ = target.setAnimatedValue(value, kind) }
            }
        }
    }
}

/// Values by name, for animations bound to `.parameter` and for the app, as RealityKit's `ParameterSet`.
@MainActor
public struct ParameterSet {

    let entity: Entity

    /// The parameter, or nil without one of the type. Setting nil removes it.
    public subscript<T: BindableData>(name: String, type: T.Type = T.self) -> BindableValue<T>? {
        get {
            (entity.parameterValues[name] as? T).map {
                BindableValue($0, animatedValue: entity.animatedParameterValues[name] as? T)
            }
        }
        nonmutating set {
            entity.parameterValues[name] = newValue?.baseValue
            entity.animatedParameterValues[name] = newValue?.animatedValue
        }
    }
}

extension Entity {

    public typealias ParameterSet = SceneReality.ParameterSet

    public var parameters: ParameterSet {
        get { ParameterSet(entity: self) }
        set {}
    }

    public var bindableValues: BindableValuesReference {
        get { BindableValuesReference(entity: self) }
        set {}
    }

    /// The entity at a path from it, made with `BindTarget.entity(_:)`, or nil where there's none.
    public subscript(entityPath: BindTarget.EntityPath) -> Entity? {
        entityPath.`self`.resolve(from: self)?.entity
    }
}

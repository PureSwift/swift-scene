import SceneCore

/// How an animated value is sampled between its keys (`MDLAnimatedValueInterpolation`).
public enum AnimatedValueInterpolation: UInt, Hashable, Sendable {
    /// The value of the key at or before the time.
    case constant = 0
    case linear = 1
}

/// The precision values were set in (`MDLDataPrecision`).
public enum DataPrecision: UInt, Hashable, Sendable {
    case undefined = 0
    case float = 1
    case double = 2
}

/// A value an `AnimatedValue` can hold.
public protocol AnimatableValue: Sendable {
    /// The value before any is set.
    static var initialValue: Self { get }
    /// The precision setting a value of this type gives an animated value.
    static var precision: DataPrecision { get }
    /// The value `t` of the way from `a` to `b`, as a single animated value interpolates.
    static func interpolate(_ a: Self, _ b: Self, _ t: Double) -> Self
    /// Component by component, as an animated array interpolates its elements.
    static func interpolateComponents(_ a: Self, _ b: Self, _ t: Double) -> Self
}

extension AnimatableValue {
    public static func interpolate(_ a: Self, _ b: Self, _ t: Double) -> Self { interpolateComponents(a, b, t) }
}

extension Float: AnimatableValue {
    public static var initialValue: Float { 0 }
    public static var precision: DataPrecision { .float }
    public static func interpolateComponents(_ a: Float, _ b: Float, _ t: Double) -> Float { a + (b - a) * Float(t) }
}

extension Double: AnimatableValue {
    public static var initialValue: Double { 0 }
    public static var precision: DataPrecision { .double }
    public static func interpolateComponents(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
}

extension SIMD2: AnimatableValue where Scalar: AnimatableValue & BinaryFloatingPoint {
    public static var initialValue: SIMD2<Scalar> { .zero }
    public static var precision: DataPrecision { Scalar.precision }
    public static func interpolateComponents(_ a: SIMD2<Scalar>, _ b: SIMD2<Scalar>, _ t: Double) -> SIMD2<Scalar> {
        a + (b - a) * Scalar(t)
    }
}

extension SIMD3: AnimatableValue where Scalar: AnimatableValue & BinaryFloatingPoint {
    public static var initialValue: SIMD3<Scalar> { .zero }
    public static var precision: DataPrecision { Scalar.precision }
    public static func interpolateComponents(_ a: SIMD3<Scalar>, _ b: SIMD3<Scalar>, _ t: Double) -> SIMD3<Scalar> {
        a + (b - a) * Scalar(t)
    }
}

extension SIMD4: AnimatableValue where Scalar: AnimatableValue & BinaryFloatingPoint {
    public static var initialValue: SIMD4<Scalar> { .zero }
    public static var precision: DataPrecision { Scalar.precision }
    public static func interpolateComponents(_ a: SIMD4<Scalar>, _ b: SIMD4<Scalar>, _ t: Double) -> SIMD4<Scalar> {
        a + (b - a) * Scalar(t)
    }
}

extension Quaternion: AnimatableValue {
    /// A zero quaternion, as Model I/O returns before any key is set.
    public static var initialValue: Quaternion { Quaternion(vector: .zero) }
    public static var precision: DataPrecision { .float }
    /// Spherical, along the shorter arc.
    public static func interpolate(_ a: Quaternion, _ b: Quaternion, _ t: Double) -> Quaternion {
        slerp(from: a, to: b, t: Float(t))
    }
    public static func interpolateComponents(_ a: Quaternion, _ b: Quaternion, _ t: Double) -> Quaternion {
        Quaternion(vector: a.vector + (b.vector - a.vector) * Float(t))
    }
}

extension Matrix4x4: AnimatableValue {
    public static var initialValue: Matrix4x4 { Matrix4x4(diagonal: .zero) }
    public static var precision: DataPrecision { .float }
    /// Element by element, as Model I/O does: halfway between two rotations isn't a rotation.
    public static func interpolateComponents(_ a: Matrix4x4, _ b: Matrix4x4, _ t: Double) -> Matrix4x4 {
        let f = Float(t)
        return Matrix4x4(a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f,
                         a[3] + (b[3] - a[3]) * f)
    }
}

/// A value keyed at times (`MDLAnimatedScalar`, `MDLAnimatedVector3`, `MDLAnimatedQuaternion` and the rest), one
/// generic in place of Model I/O's classes per type.
///
/// Sampling holds the first value before the first key and the last after the last. Keys set one at a time stay in
/// time order; `reset(values:times:)` keeps them in the order given, as Model I/O does, and sampling those compares
/// with the last key before the first.
public struct AnimatedValue<Value: AnimatableValue>: Sendable {

    public private(set) var times: [Double] = []
    public private(set) var values: [Value] = []
    public var interpolation: AnimatedValueInterpolation = .linear
    /// Set by the first key; Perry sets it from whether the float or the double setter was called.
    public var precision: DataPrecision = .undefined

    public init() {}

    public init(_ value: Value, at time: Double) {
        set(value, at: time)
    }

    public var timeSampleCount: Int { times.count }
    /// Whether it has more than one key.
    public var isAnimated: Bool { times.count > 1 }
    public var minimumTime: Double { times.first ?? 0 }
    public var maximumTime: Double { times.last ?? 0 }

    /// Sets the key at `time`, replacing one already there.
    public mutating func set(_ value: Value, at time: Double) {
        if precision == .undefined { precision = Value.precision }
        if let index = times.firstIndex(of: time) {
            values[index] = value
        } else {
            let index = times.firstIndex { $0 > time } ?? times.endIndex
            times.insert(time, at: index)
            values.insert(value, at: index)
        }
    }

    /// Replaces every key, in the order given; extra values or times are ignored.
    public mutating func reset(values newValues: [Value], times newTimes: [Double]) {
        let count = Swift.min(newValues.count, newTimes.count)
        values = Array(newValues.prefix(count))
        times = Array(newTimes.prefix(count))
        if precision == .undefined, count > 0 { precision = Value.precision }
    }

    public mutating func clear() {
        times = []
        values = []
    }

    /// The value at `time`.
    public func value(at time: Double) -> Value {
        guard let first = times.first, let last = times.last else { return Value.initialValue }
        // The last key is checked first, as in Model I/O: it matters only for keys out of time order.
        if time >= last { return values[values.count - 1] }
        if time <= first { return values[0] }
        guard let index = Self.interval(times, time) else { return values[values.count - 1] }
        if interpolation == .constant { return values[index] }
        let span = times[index + 1] - times[index]
        let t = span > 0 ? (time - times[index]) / span : 0
        return Value.interpolate(values[index], values[index + 1], t)
    }

    /// The `i` with `times[i] <= time < times[i + 1]`.
    static func interval(_ times: [Double], _ time: Double) -> Int? {
        for index in 0..<(times.count - 1) where times[index] <= time && time < times[index + 1] {
            return index
        }
        return nil
    }
}

/// A fixed number of values keyed at times (`MDLAnimatedScalarArray`, `MDLAnimatedVector3Array`,
/// `MDLAnimatedQuaternionArray`). Elements interpolate component by component, quaternions included.
public struct AnimatedArray<Element: AnimatableValue>: Sendable {

    public let elementCount: Int
    public private(set) var times: [Double] = []
    public private(set) var values: [[Element]] = []
    public var interpolation: AnimatedValueInterpolation = .linear
    public var precision: DataPrecision = .undefined

    public init(elementCount: Int) {
        self.elementCount = Swift.max(elementCount, 0)
    }

    public var timeSampleCount: Int { times.count }
    public var isAnimated: Bool { times.count > 1 }
    public var minimumTime: Double { times.first ?? 0 }
    public var maximumTime: Double { times.last ?? 0 }

    /// Sets the key at `time`. An array of any other length than `elementCount` is ignored, as in Model I/O.
    public mutating func set(_ array: [Element], at time: Double) {
        guard array.count == elementCount else { return }
        if precision == .undefined { precision = Element.precision }
        if let index = times.firstIndex(of: time) {
            values[index] = array
        } else {
            let index = times.firstIndex { $0 > time } ?? times.endIndex
            times.insert(time, at: index)
            values.insert(array, at: index)
        }
    }

    /// Replaces every key from `elements`, `elementCount` per time, in the order given.
    public mutating func reset(elements: [Element], times newTimes: [Double]) {
        let count = elementCount > 0 ? Swift.min(newTimes.count, elements.count / elementCount) : 0
        times = Array(newTimes.prefix(count))
        values = (0..<count).map { Array(elements[$0 * elementCount..<($0 + 1) * elementCount]) }
        if precision == .undefined, count > 0 { precision = Element.precision }
    }

    public mutating func clear() {
        times = []
        values = []
    }

    /// The values at `time`; `elementCount` initial values before any key is set.
    public func value(at time: Double) -> [Element] {
        guard let first = times.first, let last = times.last else {
            return Array(repeating: Element.initialValue, count: elementCount)
        }
        // The last key is checked first, as in Model I/O: it matters only for keys out of time order.
        if time >= last { return values[values.count - 1] }
        if time <= first { return values[0] }
        guard let index = AnimatedValue<Element>.interval(times, time) else { return values[values.count - 1] }
        if interpolation == .constant { return values[index] }
        let span = times[index + 1] - times[index]
        let t = span > 0 ? (time - times[index]) / span : 0
        return zip(values[index], values[index + 1]).map { Element.interpolateComponents($0, $1, t) }
    }
}

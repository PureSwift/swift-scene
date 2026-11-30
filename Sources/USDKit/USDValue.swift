#if !canImport(Darwin)

/// A type that can be wrapped in a `USDValue`.
public protocol USDValueProtocol: Sendable {}

extension Bool: USDValueProtocol {}
extension UInt8: USDValueProtocol {}
extension Int32: USDValueProtocol {}
extension UInt32: USDValueProtocol {}
extension Int64: USDValueProtocol {}
extension UInt64: USDValueProtocol {}
extension Float: USDValueProtocol {}
extension Double: USDValueProtocol {}
extension String: USDValueProtocol {}
extension USDToken: USDValueProtocol {}
extension Array: USDValueProtocol where Element: USDValueProtocol {}

/// A type-erased container for a value stored in a Universal Scene Description file.
public struct USDValue: Sendable {
    private let contents: (any USDValueProtocol)?

    /// An empty value.
    public init() { contents = nil }

    /// Wraps `value`.
    public init<T: USDValueProtocol>(_ value: T) { contents = value }

    /// Whether this value is empty.
    public var isEmpty: Bool { contents == nil }

    /// The name of the wrapped type, or an empty string for an empty value.
    public var typeName: String { contents.map { String(describing: type(of: $0)) } ?? "" }

    /// Whether the wrapped value is an array.
    public var isArray: Bool { contents.map { $0 is any _USDArray } ?? false }

    /// Whether the wrapped value is a `T`.
    public func isHolding<T: USDValueProtocol>(_ type: T.Type) -> Bool { contents is T }

    /// The wrapped value as a `T`, or nil if it holds another type.
    public func value<T: USDValueProtocol>(as type: T.Type = T.self) -> T? { contents as? T }

    /// The wrapped value as a `T`. Check `isHolding(_:)` first; holding another type traps.
    public func unsafeValue<T: USDValueProtocol>(assumingType type: T.Type) -> T { contents as! T }
}

private protocol _USDArray {}
extension Array: _USDArray {}

extension USDValue {
    /// A 2-component double-precision vector.
    @frozen public struct Vec2d: USDValueProtocol, Hashable {
        public var x, y: Double

        public init(_ x: Double, _ y: Double) {
            self.x = x; self.y = y
        }

        public init() { x = 0; y = 0 }

        public subscript(index: Int) -> Double {
            get {
                switch index {
                case 0: return x
                case 1: return y
                default: preconditionFailure("Vec2d index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                default: preconditionFailure("Vec2d index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 2-component single-precision vector.
    @frozen public struct Vec2f: USDValueProtocol, Hashable {
        public var x, y: Float

        public init(_ x: Float, _ y: Float) {
            self.x = x; self.y = y
        }

        public init() { x = 0; y = 0 }

        public subscript(index: Int) -> Float {
            get {
                switch index {
                case 0: return x
                case 1: return y
                default: preconditionFailure("Vec2f index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                default: preconditionFailure("Vec2f index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 2-component 32-bit integer vector.
    @frozen public struct Vec2i: USDValueProtocol, Hashable {
        public var x, y: Int32

        public init(_ x: Int32, _ y: Int32) {
            self.x = x; self.y = y
        }

        public init() { x = 0; y = 0 }

        public subscript(index: Int) -> Int32 {
            get {
                switch index {
                case 0: return x
                case 1: return y
                default: preconditionFailure("Vec2i index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                default: preconditionFailure("Vec2i index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 3-component double-precision vector.
    @frozen public struct Vec3d: USDValueProtocol, Hashable {
        public var x, y, z: Double

        public init(_ x: Double, _ y: Double, _ z: Double) {
            self.x = x; self.y = y; self.z = z
        }

        public init() { x = 0; y = 0; z = 0 }

        public subscript(index: Int) -> Double {
            get {
                switch index {
                case 0: return x
                case 1: return y
                case 2: return z
                default: preconditionFailure("Vec3d index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                case 2: z = newValue
                default: preconditionFailure("Vec3d index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 3-component single-precision vector.
    @frozen public struct Vec3f: USDValueProtocol, Hashable {
        public var x, y, z: Float

        public init(_ x: Float, _ y: Float, _ z: Float) {
            self.x = x; self.y = y; self.z = z
        }

        public init() { x = 0; y = 0; z = 0 }

        public subscript(index: Int) -> Float {
            get {
                switch index {
                case 0: return x
                case 1: return y
                case 2: return z
                default: preconditionFailure("Vec3f index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                case 2: z = newValue
                default: preconditionFailure("Vec3f index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 3-component 32-bit integer vector.
    @frozen public struct Vec3i: USDValueProtocol, Hashable {
        public var x, y, z: Int32

        public init(_ x: Int32, _ y: Int32, _ z: Int32) {
            self.x = x; self.y = y; self.z = z
        }

        public init() { x = 0; y = 0; z = 0 }

        public subscript(index: Int) -> Int32 {
            get {
                switch index {
                case 0: return x
                case 1: return y
                case 2: return z
                default: preconditionFailure("Vec3i index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                case 2: z = newValue
                default: preconditionFailure("Vec3i index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 4-component double-precision vector.
    @frozen public struct Vec4d: USDValueProtocol, Hashable {
        public var x, y, z, w: Double

        public init(_ x: Double, _ y: Double, _ z: Double, _ w: Double) {
            self.x = x; self.y = y; self.z = z; self.w = w
        }

        public init() { x = 0; y = 0; z = 0; w = 0 }

        public subscript(index: Int) -> Double {
            get {
                switch index {
                case 0: return x
                case 1: return y
                case 2: return z
                case 3: return w
                default: preconditionFailure("Vec4d index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                case 2: z = newValue
                case 3: w = newValue
                default: preconditionFailure("Vec4d index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 4-component single-precision vector.
    @frozen public struct Vec4f: USDValueProtocol, Hashable {
        public var x, y, z, w: Float

        public init(_ x: Float, _ y: Float, _ z: Float, _ w: Float) {
            self.x = x; self.y = y; self.z = z; self.w = w
        }

        public init() { x = 0; y = 0; z = 0; w = 0 }

        public subscript(index: Int) -> Float {
            get {
                switch index {
                case 0: return x
                case 1: return y
                case 2: return z
                case 3: return w
                default: preconditionFailure("Vec4f index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                case 2: z = newValue
                case 3: w = newValue
                default: preconditionFailure("Vec4f index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 4-component 32-bit integer vector.
    @frozen public struct Vec4i: USDValueProtocol, Hashable {
        public var x, y, z, w: Int32

        public init(_ x: Int32, _ y: Int32, _ z: Int32, _ w: Int32) {
            self.x = x; self.y = y; self.z = z; self.w = w
        }

        public init() { x = 0; y = 0; z = 0; w = 0 }

        public subscript(index: Int) -> Int32 {
            get {
                switch index {
                case 0: return x
                case 1: return y
                case 2: return z
                case 3: return w
                default: preconditionFailure("Vec4i index out of range")
                }
            }
            set {
                switch index {
                case 0: x = newValue
                case 1: y = newValue
                case 2: z = newValue
                case 3: w = newValue
                default: preconditionFailure("Vec4i index out of range")
                }
            }
        }
    }
}

extension USDValue {
    /// A 2×2 double-precision matrix, stored by rows as USD does.
    @frozen public struct Matrix2d: USDValueProtocol, Hashable {
        public typealias VectorType = Vec2d
        public var rows: [Vec2d]

        /// The identity scaled by `diagonal`.
        public init(diagonal: Double = 1) {
            rows = (0..<2).map { row in
                var vector = Vec2d()
                vector[row] = diagonal
                return vector
            }
        }

        public init(rows: [Vec2d]) {
            precondition(rows.count == 2, "Matrix2d needs 2 rows")
            self.rows = rows
        }

        public subscript(row: Int, column: Int) -> Double {
            get { rows[row][column] }
            set { rows[row][column] = newValue }
        }

        public static var identity: Matrix2d { Matrix2d() }
    }
}

extension USDValue {
    /// A 3×3 double-precision matrix, stored by rows as USD does.
    @frozen public struct Matrix3d: USDValueProtocol, Hashable {
        public typealias VectorType = Vec3d
        public var rows: [Vec3d]

        /// The identity scaled by `diagonal`.
        public init(diagonal: Double = 1) {
            rows = (0..<3).map { row in
                var vector = Vec3d()
                vector[row] = diagonal
                return vector
            }
        }

        public init(rows: [Vec3d]) {
            precondition(rows.count == 3, "Matrix3d needs 3 rows")
            self.rows = rows
        }

        public subscript(row: Int, column: Int) -> Double {
            get { rows[row][column] }
            set { rows[row][column] = newValue }
        }

        public static var identity: Matrix3d { Matrix3d() }
    }
}

extension USDValue {
    /// A 4×4 double-precision matrix, stored by rows as USD does.
    @frozen public struct Matrix4d: USDValueProtocol, Hashable {
        public typealias VectorType = Vec4d
        public var rows: [Vec4d]

        /// The identity scaled by `diagonal`.
        public init(diagonal: Double = 1) {
            rows = (0..<4).map { row in
                var vector = Vec4d()
                vector[row] = diagonal
                return vector
            }
        }

        public init(rows: [Vec4d]) {
            precondition(rows.count == 4, "Matrix4d needs 4 rows")
            self.rows = rows
        }

        public subscript(row: Int, column: Int) -> Double {
            get { rows[row][column] }
            set { rows[row][column] = newValue }
        }

        public static var identity: Matrix4d { Matrix4d() }
    }
}

#endif

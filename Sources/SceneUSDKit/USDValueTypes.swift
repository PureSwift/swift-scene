// USDKit's fixed-size value types: vectors, quaternions and matrices, as `GfVec`, `GfQuat` and `GfMatrix` hold them,
// matching Apple's USDKit declarations. Values are kept in SIMD storage; matrix rows and columns are `InlineArray`s, as
// in USDKit, so those subscripts need an OS with `InlineArray`.

extension USDValue {
    /// A 2-component `Double` vector (`GfVec2d`).
    @frozen public struct Vec2d: Sendable {
        internal var _storage: SIMD2<Double>

        public init() { _storage = SIMD2(repeating: 0) }
        public init(_ x: Double, _ y: Double) { _storage = SIMD2(x, y) }
        public init(_ simd: SIMD2<Double>) { _storage = simd }
        public var x: Double {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Double {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var simd: SIMD2<Double> { _storage }
        public subscript(index: Int) -> Double {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    /// A 2-component `Float` vector (`GfVec2f`).
    @frozen public struct Vec2f: Sendable {
        internal var _storage: SIMD2<Float>

        public init() { _storage = SIMD2(repeating: 0) }
        public init(_ x: Float, _ y: Float) { _storage = SIMD2(x, y) }
        public init(_ simd: SIMD2<Float>) { _storage = simd }
        public var x: Float {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Float {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var simd: SIMD2<Float> { _storage }
        public subscript(index: Int) -> Float {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    /// A 2-component `Float16` vector (`GfVec2h`).
    @frozen public struct Vec2h: Sendable {
        internal var _storage: SIMD2<Float16>

        public init() { _storage = SIMD2(repeating: 0) }
        public init(_ x: Float16, _ y: Float16) { _storage = SIMD2(x, y) }
        public var x: Float16 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Float16 {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var simd: SIMD2<Float16> { _storage }
        public subscript(index: Int) -> Float16 {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }
    #endif

    /// A 2-component `Int32` vector (`GfVec2i`).
    @frozen public struct Vec2i: Sendable {
        internal var _storage: SIMD2<Int32>

        public init() { _storage = SIMD2(repeating: 0) }
        public init(_ x: Int, _ y: Int) { _storage = SIMD2(Int32(x), Int32(y)) }
        @_disfavoredOverload public init(_ x: Int32, _ y: Int32) { _storage = SIMD2(x, y) }
        public init(_ simd: SIMD2<Int32>) { _storage = simd }
        public var x: Int32 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Int32 {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var simd: SIMD2<Int32> { _storage }
        public subscript(index: Int) -> Int32 {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    /// A 3-component `Double` vector (`GfVec3d`).
    @frozen public struct Vec3d: Sendable {
        internal var _storage: SIMD3<Double>

        public init() { _storage = SIMD3(repeating: 0) }
        public init(_ x: Double, _ y: Double, _ z: Double) { _storage = SIMD3(x, y, z) }
        public init(_ simd: SIMD3<Double>) { _storage = simd }
        public var x: Double {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Double {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Double {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var simd: SIMD3<Double> { _storage }
        public subscript(index: Int) -> Double {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    /// A 3-component `Float` vector (`GfVec3f`).
    @frozen public struct Vec3f: Sendable {
        internal var _storage: SIMD3<Float>

        public init() { _storage = SIMD3(repeating: 0) }
        public init(_ x: Float, _ y: Float, _ z: Float) { _storage = SIMD3(x, y, z) }
        public init(_ simd: SIMD3<Float>) { _storage = simd }
        public var x: Float {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Float {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Float {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var simd: SIMD3<Float> { _storage }
        public subscript(index: Int) -> Float {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    /// A 3-component `Float16` vector (`GfVec3h`).
    @frozen public struct Vec3h: Sendable {
        internal var _storage: SIMD3<Float16>

        public init() { _storage = SIMD3(repeating: 0) }
        public init(_ x: Float16, _ y: Float16, _ z: Float16) { _storage = SIMD3(x, y, z) }
        public var x: Float16 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Float16 {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Float16 {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var simd: SIMD3<Float16> { _storage }
        public subscript(index: Int) -> Float16 {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }
    #endif

    /// A 3-component `Int32` vector (`GfVec3i`).
    @frozen public struct Vec3i: Sendable {
        internal var _storage: SIMD3<Int32>

        public init() { _storage = SIMD3(repeating: 0) }
        public init(_ x: Int, _ y: Int, _ z: Int) { _storage = SIMD3(Int32(x), Int32(y), Int32(z)) }
        @_disfavoredOverload public init(_ x: Int32, _ y: Int32, _ z: Int32) { _storage = SIMD3(x, y, z) }
        public init(_ simd: SIMD3<Int32>) { _storage = simd }
        public var x: Int32 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Int32 {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Int32 {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var simd: SIMD3<Int32> { _storage }
        public subscript(index: Int) -> Int32 {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    /// A 4-component `Double` vector (`GfVec4d`).
    @frozen public struct Vec4d: Sendable {
        internal var _storage: SIMD4<Double>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(_ x: Double, _ y: Double, _ z: Double, _ w: Double) { _storage = SIMD4(x, y, z, w) }
        public init(_ simd: SIMD4<Double>) { _storage = simd }
        public var x: Double {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Double {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Double {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var w: Double {
            get { _storage[3] }
            set { _storage[3] = newValue }
        }
        public var simd: SIMD4<Double> { _storage }
        public subscript(index: Int) -> Double {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    /// A 4-component `Float` vector (`GfVec4f`).
    @frozen public struct Vec4f: Sendable {
        internal var _storage: SIMD4<Float>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(_ x: Float, _ y: Float, _ z: Float, _ w: Float) { _storage = SIMD4(x, y, z, w) }
        public init(_ simd: SIMD4<Float>) { _storage = simd }
        public var x: Float {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Float {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Float {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var w: Float {
            get { _storage[3] }
            set { _storage[3] = newValue }
        }
        public var simd: SIMD4<Float> { _storage }
        public subscript(index: Int) -> Float {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    /// A 4-component `Float16` vector (`GfVec4h`).
    @frozen public struct Vec4h: Sendable {
        internal var _storage: SIMD4<Float16>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(_ x: Float16, _ y: Float16, _ z: Float16, _ w: Float16) { _storage = SIMD4(x, y, z, w) }
        public var x: Float16 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Float16 {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Float16 {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var w: Float16 {
            get { _storage[3] }
            set { _storage[3] = newValue }
        }
        public var simd: SIMD4<Float16> { _storage }
        public subscript(index: Int) -> Float16 {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }
    #endif

    /// A 4-component `Int32` vector (`GfVec4i`).
    @frozen public struct Vec4i: Sendable {
        internal var _storage: SIMD4<Int32>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(_ x: Int, _ y: Int, _ z: Int, _ w: Int) { _storage = SIMD4(Int32(x), Int32(y), Int32(z), Int32(w)) }
        @_disfavoredOverload public init(_ x: Int32, _ y: Int32, _ z: Int32, _ w: Int32) { _storage = SIMD4(x, y, z, w) }
        public init(_ simd: SIMD4<Int32>) { _storage = simd }
        public var x: Int32 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var y: Int32 {
            get { _storage[1] }
            set { _storage[1] = newValue }
        }
        public var z: Int32 {
            get { _storage[2] }
            set { _storage[2] = newValue }
        }
        public var w: Int32 {
            get { _storage[3] }
            set { _storage[3] = newValue }
        }
        public var simd: SIMD4<Int32> { _storage }
        public subscript(index: Int) -> Int32 {
            get { _storage[index] }
            set { _storage[index] = newValue }
        }
    }

    /// A `Float` quaternion (`GfQuatf`): a real part and an imaginary vector.
    @frozen public struct Quatf: Sendable {
        internal var _storage: SIMD4<Float>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(real: Float, imaginary: Vec3f) { _storage = SIMD4(real, imaginary.x, imaginary.y, imaginary.z) }
        public var real: Float {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var imaginary: Vec3f {
            get { Vec3f(_storage[1], _storage[2], _storage[3]) }
            set { (_storage[1], _storage[2], _storage[3]) = (newValue.x, newValue.y, newValue.z) }
        }
        public static var zero: Quatf { Quatf() }
        public static var identity: Quatf { Quatf(real: 1, imaginary: Vec3f()) }
    }

    /// A `Double` quaternion (`GfQuatd`): a real part and an imaginary vector.
    @frozen public struct Quatd: Sendable {
        internal var _storage: SIMD4<Double>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(real: Double, imaginary: Vec3d) { _storage = SIMD4(real, imaginary.x, imaginary.y, imaginary.z) }
        public var real: Double {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var imaginary: Vec3d {
            get { Vec3d(_storage[1], _storage[2], _storage[3]) }
            set { (_storage[1], _storage[2], _storage[3]) = (newValue.x, newValue.y, newValue.z) }
        }
        public static var zero: Quatd { Quatd() }
        public static var identity: Quatd { Quatd(real: 1, imaginary: Vec3d()) }
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    /// A `Float16` quaternion (`GfQuath`): a real part and an imaginary vector.
    @frozen public struct Quath: Sendable {
        internal var _storage: SIMD4<Float16>

        public init() { _storage = SIMD4(repeating: 0) }
        public init(real: Float16, imaginary: Vec3h) { _storage = SIMD4(real, imaginary.x, imaginary.y, imaginary.z) }
        public var real: Float16 {
            get { _storage[0] }
            set { _storage[0] = newValue }
        }
        public var imaginary: Vec3h {
            get { Vec3h(_storage[1], _storage[2], _storage[3]) }
            set { (_storage[1], _storage[2], _storage[3]) = (newValue.x, newValue.y, newValue.z) }
        }
        public static var zero: Quath { Quath() }
        public static var identity: Quath { Quath(real: 1, imaginary: Vec3h()) }
    }
    #endif

    /// A 2×2 `Double` matrix (`GfMatrix2d`), row by row.
    @frozen public struct Matrix2d: Sendable {
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public typealias VectorType = InlineArray<2, Double>
        /// Row-major elements.
        internal var _storage: SIMD4<Double>

        public init(_ m00: Double, _ m01: Double, _ m10: Double, _ m11: Double) {
            _storage = SIMD4(repeating: 0)
            _storage[0] = m00
            _storage[1] = m01
            _storage[2] = m10
            _storage[3] = m11
        }
        public init(diagonal s: Double) {
            _storage = SIMD4(repeating: 0)
            for i in 0..<2 { _storage[i * 2 + i] = s }
        }
        /// Row `index`.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(index: Int) -> VectorType {
            get { VectorType { _storage[index * 2 + $0] } }
            set { for column in 0..<2 { _storage[index * 2 + column] = newValue[column] } }
        }
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(column index: Int) -> VectorType {
            get { VectorType { _storage[$0 * 2 + index] } }
            set { for row in 0..<2 { _storage[row * 2 + index] = newValue[row] } }
        }
    }

    /// A 2×2 `Float` matrix (`GfMatrix2f`), row by row.
    @frozen public struct Matrix2f: Sendable {
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public typealias VectorType = InlineArray<2, Float>
        /// Row-major elements.
        internal var _storage: SIMD4<Float>

        public init(_ m00: Float, _ m01: Float, _ m10: Float, _ m11: Float) {
            _storage = SIMD4(repeating: 0)
            _storage[0] = m00
            _storage[1] = m01
            _storage[2] = m10
            _storage[3] = m11
        }
        public init(diagonal s: Float) {
            _storage = SIMD4(repeating: 0)
            for i in 0..<2 { _storage[i * 2 + i] = s }
        }
        /// Row `index`.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(index: Int) -> VectorType {
            get { VectorType { _storage[index * 2 + $0] } }
            set { for column in 0..<2 { _storage[index * 2 + column] = newValue[column] } }
        }
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(column index: Int) -> VectorType {
            get { VectorType { _storage[$0 * 2 + index] } }
            set { for row in 0..<2 { _storage[row * 2 + index] = newValue[row] } }
        }
    }

    /// A 3×3 `Double` matrix (`GfMatrix3d`), row by row.
    @frozen public struct Matrix3d: Sendable {
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public typealias VectorType = InlineArray<3, Double>
        /// Row-major elements, in the first 9.
        internal var _storage: SIMD16<Double>

        public init(_ m00: Double, _ m01: Double, _ m02: Double, _ m10: Double, _ m11: Double, _ m12: Double, _ m20: Double, _ m21: Double, _ m22: Double) {
            _storage = SIMD16(repeating: 0)
            _storage[0] = m00
            _storage[1] = m01
            _storage[2] = m02
            _storage[3] = m10
            _storage[4] = m11
            _storage[5] = m12
            _storage[6] = m20
            _storage[7] = m21
            _storage[8] = m22
        }
        public init(diagonal s: Double) {
            _storage = SIMD16(repeating: 0)
            for i in 0..<3 { _storage[i * 3 + i] = s }
        }
        /// Row `index`.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(index: Int) -> VectorType {
            get { VectorType { _storage[index * 3 + $0] } }
            set { for column in 0..<3 { _storage[index * 3 + column] = newValue[column] } }
        }
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(column index: Int) -> VectorType {
            get { VectorType { _storage[$0 * 3 + index] } }
            set { for row in 0..<3 { _storage[row * 3 + index] = newValue[row] } }
        }
    }

    /// A 3×3 `Float` matrix (`GfMatrix3f`), row by row.
    @frozen public struct Matrix3f: Sendable {
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public typealias VectorType = InlineArray<3, Float>
        /// Row-major elements, in the first 9.
        internal var _storage: SIMD16<Float>

        public init(_ m00: Float, _ m01: Float, _ m02: Float, _ m10: Float, _ m11: Float, _ m12: Float, _ m20: Float, _ m21: Float, _ m22: Float) {
            _storage = SIMD16(repeating: 0)
            _storage[0] = m00
            _storage[1] = m01
            _storage[2] = m02
            _storage[3] = m10
            _storage[4] = m11
            _storage[5] = m12
            _storage[6] = m20
            _storage[7] = m21
            _storage[8] = m22
        }
        public init(diagonal s: Float) {
            _storage = SIMD16(repeating: 0)
            for i in 0..<3 { _storage[i * 3 + i] = s }
        }
        /// Row `index`.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(index: Int) -> VectorType {
            get { VectorType { _storage[index * 3 + $0] } }
            set { for column in 0..<3 { _storage[index * 3 + column] = newValue[column] } }
        }
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(column index: Int) -> VectorType {
            get { VectorType { _storage[$0 * 3 + index] } }
            set { for row in 0..<3 { _storage[row * 3 + index] = newValue[row] } }
        }
    }

    /// A 4×4 `Double` matrix (`GfMatrix4d`), row by row.
    @frozen public struct Matrix4d: Sendable {
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public typealias VectorType = InlineArray<4, Double>
        /// Row-major elements.
        internal var _storage: SIMD16<Double>

        public init(_ m00: Double, _ m01: Double, _ m02: Double, _ m03: Double, _ m10: Double, _ m11: Double, _ m12: Double, _ m13: Double, _ m20: Double, _ m21: Double, _ m22: Double, _ m23: Double, _ m30: Double, _ m31: Double, _ m32: Double, _ m33: Double) {
            _storage = SIMD16(repeating: 0)
            _storage[0] = m00
            _storage[1] = m01
            _storage[2] = m02
            _storage[3] = m03
            _storage[4] = m10
            _storage[5] = m11
            _storage[6] = m12
            _storage[7] = m13
            _storage[8] = m20
            _storage[9] = m21
            _storage[10] = m22
            _storage[11] = m23
            _storage[12] = m30
            _storage[13] = m31
            _storage[14] = m32
            _storage[15] = m33
        }
        public init(diagonal s: Double) {
            _storage = SIMD16(repeating: 0)
            for i in 0..<4 { _storage[i * 4 + i] = s }
        }
        /// Row `index`.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(index: Int) -> VectorType {
            get { VectorType { _storage[index * 4 + $0] } }
            set { for column in 0..<4 { _storage[index * 4 + column] = newValue[column] } }
        }
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(column index: Int) -> VectorType {
            get { VectorType { _storage[$0 * 4 + index] } }
            set { for row in 0..<4 { _storage[row * 4 + index] = newValue[row] } }
        }
    }

    /// A 4×4 `Float` matrix (`GfMatrix4f`), row by row.
    @frozen public struct Matrix4f: Sendable {
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public typealias VectorType = InlineArray<4, Float>
        /// Row-major elements.
        internal var _storage: SIMD16<Float>

        public init(_ m00: Float, _ m01: Float, _ m02: Float, _ m03: Float, _ m10: Float, _ m11: Float, _ m12: Float, _ m13: Float, _ m20: Float, _ m21: Float, _ m22: Float, _ m23: Float, _ m30: Float, _ m31: Float, _ m32: Float, _ m33: Float) {
            _storage = SIMD16(repeating: 0)
            _storage[0] = m00
            _storage[1] = m01
            _storage[2] = m02
            _storage[3] = m03
            _storage[4] = m10
            _storage[5] = m11
            _storage[6] = m12
            _storage[7] = m13
            _storage[8] = m20
            _storage[9] = m21
            _storage[10] = m22
            _storage[11] = m23
            _storage[12] = m30
            _storage[13] = m31
            _storage[14] = m32
            _storage[15] = m33
        }
        public init(diagonal s: Float) {
            _storage = SIMD16(repeating: 0)
            for i in 0..<4 { _storage[i * 4 + i] = s }
        }
        /// Row `index`.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(index: Int) -> VectorType {
            get { VectorType { _storage[index * 4 + $0] } }
            set { for column in 0..<4 { _storage[index * 4 + column] = newValue[column] } }
        }
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public subscript(column index: Int) -> VectorType {
            get { VectorType { _storage[$0 * 4 + index] } }
            set { for row in 0..<4 { _storage[row * 4 + index] = newValue[row] } }
        }
    }

}

extension USDValue.Vec2d: Equatable {
    public static func == (lhs: USDValue.Vec2d, rhs: USDValue.Vec2d) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec2d: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec2d: BitwiseCopyable {}

extension USDValue.Vec2d: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Double...) {
        precondition(elements.count == 2, "USDValue.Vec2d needs 2 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec2d: CustomStringConvertible {
    public var description: String { "(" + (0..<2).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

extension USDValue.Vec2f: Equatable {
    public static func == (lhs: USDValue.Vec2f, rhs: USDValue.Vec2f) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec2f: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec2f: BitwiseCopyable {}

extension USDValue.Vec2f: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Float...) {
        precondition(elements.count == 2, "USDValue.Vec2f needs 2 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec2f: CustomStringConvertible {
    public var description: String { "(" + (0..<2).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec2h: Equatable {
    public static func == (lhs: USDValue.Vec2h, rhs: USDValue.Vec2h) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec2h: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec2h: BitwiseCopyable {}

extension USDValue.Vec2h: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Float16...) {
        precondition(elements.count == 2, "USDValue.Vec2h needs 2 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec2h: CustomStringConvertible {
    public var description: String { "(" + (0..<2).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}
#endif

extension USDValue.Vec2i: Equatable {
    public static func == (lhs: USDValue.Vec2i, rhs: USDValue.Vec2i) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec2i: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec2i: BitwiseCopyable {}

extension USDValue.Vec2i: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Int32...) {
        precondition(elements.count == 2, "USDValue.Vec2i needs 2 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec2i: CustomStringConvertible {
    public var description: String { "(" + (0..<2).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

extension USDValue.Vec3d: Equatable {
    public static func == (lhs: USDValue.Vec3d, rhs: USDValue.Vec3d) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec3d: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec3d: BitwiseCopyable {}

extension USDValue.Vec3d: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Double...) {
        precondition(elements.count == 3, "USDValue.Vec3d needs 3 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec3d: CustomStringConvertible {
    public var description: String { "(" + (0..<3).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

extension USDValue.Vec3f: Equatable {
    public static func == (lhs: USDValue.Vec3f, rhs: USDValue.Vec3f) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec3f: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec3f: BitwiseCopyable {}

extension USDValue.Vec3f: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Float...) {
        precondition(elements.count == 3, "USDValue.Vec3f needs 3 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec3f: CustomStringConvertible {
    public var description: String { "(" + (0..<3).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec3h: Equatable {
    public static func == (lhs: USDValue.Vec3h, rhs: USDValue.Vec3h) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec3h: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec3h: BitwiseCopyable {}

extension USDValue.Vec3h: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Float16...) {
        precondition(elements.count == 3, "USDValue.Vec3h needs 3 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec3h: CustomStringConvertible {
    public var description: String { "(" + (0..<3).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}
#endif

extension USDValue.Vec3i: Equatable {
    public static func == (lhs: USDValue.Vec3i, rhs: USDValue.Vec3i) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec3i: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec3i: BitwiseCopyable {}

extension USDValue.Vec3i: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Int32...) {
        precondition(elements.count == 3, "USDValue.Vec3i needs 3 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec3i: CustomStringConvertible {
    public var description: String { "(" + (0..<3).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

extension USDValue.Vec4d: Equatable {
    public static func == (lhs: USDValue.Vec4d, rhs: USDValue.Vec4d) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec4d: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec4d: BitwiseCopyable {}

extension USDValue.Vec4d: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Double...) {
        precondition(elements.count == 4, "USDValue.Vec4d needs 4 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec4d: CustomStringConvertible {
    public var description: String { "(" + (0..<4).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

extension USDValue.Vec4f: Equatable {
    public static func == (lhs: USDValue.Vec4f, rhs: USDValue.Vec4f) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec4f: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec4f: BitwiseCopyable {}

extension USDValue.Vec4f: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Float...) {
        precondition(elements.count == 4, "USDValue.Vec4f needs 4 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec4f: CustomStringConvertible {
    public var description: String { "(" + (0..<4).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec4h: Equatable {
    public static func == (lhs: USDValue.Vec4h, rhs: USDValue.Vec4h) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec4h: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec4h: BitwiseCopyable {}

extension USDValue.Vec4h: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Float16...) {
        precondition(elements.count == 4, "USDValue.Vec4h needs 4 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec4h: CustomStringConvertible {
    public var description: String { "(" + (0..<4).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}
#endif

extension USDValue.Vec4i: Equatable {
    public static func == (lhs: USDValue.Vec4i, rhs: USDValue.Vec4i) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Vec4i: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Vec4i: BitwiseCopyable {}

extension USDValue.Vec4i: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Int32...) {
        precondition(elements.count == 4, "USDValue.Vec4i needs 4 components")
        self.init()
        for (index, element) in elements.enumerated() { _storage[index] = element }
    }
}

extension USDValue.Vec4i: CustomStringConvertible {
    public var description: String { "(" + (0..<4).map { "\(_storage[$0])" }.joined(separator: ", ") + ")" }
}

extension USDValue.Quatf: Equatable {
    public static func == (lhs: USDValue.Quatf, rhs: USDValue.Quatf) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Quatf: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Quatf: BitwiseCopyable {}

extension USDValue.Quatf: CustomStringConvertible {
    public var description: String { "(real: \(real), imaginary: \(imaginary))" }
}

extension USDValue.Quatd: Equatable {
    public static func == (lhs: USDValue.Quatd, rhs: USDValue.Quatd) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Quatd: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Quatd: BitwiseCopyable {}

extension USDValue.Quatd: CustomStringConvertible {
    public var description: String { "(real: \(real), imaginary: \(imaginary))" }
}

#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Quath: Equatable {
    public static func == (lhs: USDValue.Quath, rhs: USDValue.Quath) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Quath: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Quath: BitwiseCopyable {}

extension USDValue.Quath: CustomStringConvertible {
    public var description: String { "(real: \(real), imaginary: \(imaginary))" }
}
#endif

extension USDValue.Matrix2d: Equatable {
    public static func == (lhs: USDValue.Matrix2d, rhs: USDValue.Matrix2d) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Matrix2d: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Matrix2d: BitwiseCopyable {}

extension USDValue.Matrix2d: CustomStringConvertible {
    public var description: String {
        "[" + (0..<2).map { row in "[" + (0..<2).map { "\(_storage[row * 2 + $0])" }.joined(separator: " ") + "]" }
            .joined(separator: "\n ") + "]"
    }
}

extension USDValue.Matrix2f: Equatable {
    public static func == (lhs: USDValue.Matrix2f, rhs: USDValue.Matrix2f) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Matrix2f: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Matrix2f: BitwiseCopyable {}

extension USDValue.Matrix2f: CustomStringConvertible {
    public var description: String {
        "[" + (0..<2).map { row in "[" + (0..<2).map { "\(_storage[row * 2 + $0])" }.joined(separator: " ") + "]" }
            .joined(separator: "\n ") + "]"
    }
}

extension USDValue.Matrix3d: Equatable {
    public static func == (lhs: USDValue.Matrix3d, rhs: USDValue.Matrix3d) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Matrix3d: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Matrix3d: BitwiseCopyable {}

extension USDValue.Matrix3d: CustomStringConvertible {
    public var description: String {
        "[" + (0..<3).map { row in "[" + (0..<3).map { "\(_storage[row * 3 + $0])" }.joined(separator: " ") + "]" }
            .joined(separator: "\n ") + "]"
    }
}

extension USDValue.Matrix3f: Equatable {
    public static func == (lhs: USDValue.Matrix3f, rhs: USDValue.Matrix3f) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Matrix3f: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Matrix3f: BitwiseCopyable {}

extension USDValue.Matrix3f: CustomStringConvertible {
    public var description: String {
        "[" + (0..<3).map { row in "[" + (0..<3).map { "\(_storage[row * 3 + $0])" }.joined(separator: " ") + "]" }
            .joined(separator: "\n ") + "]"
    }
}

extension USDValue.Matrix4d: Equatable {
    public static func == (lhs: USDValue.Matrix4d, rhs: USDValue.Matrix4d) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Matrix4d: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Matrix4d: BitwiseCopyable {}

extension USDValue.Matrix4d: CustomStringConvertible {
    public var description: String {
        "[" + (0..<4).map { row in "[" + (0..<4).map { "\(_storage[row * 4 + $0])" }.joined(separator: " ") + "]" }
            .joined(separator: "\n ") + "]"
    }
}

extension USDValue.Matrix4f: Equatable {
    public static func == (lhs: USDValue.Matrix4f, rhs: USDValue.Matrix4f) -> Bool { lhs._storage == rhs._storage }
}

extension USDValue.Matrix4f: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(_storage) }
}

extension USDValue.Matrix4f: BitwiseCopyable {}

extension USDValue.Matrix4f: CustomStringConvertible {
    public var description: String {
        "[" + (0..<4).map { row in "[" + (0..<4).map { "\(_storage[row * 4 + $0])" }.joined(separator: " ") + "]" }
            .joined(separator: "\n ") + "]"
    }
}

import Testing
import SceneCore
@testable import SceneQuickDraw3D

/// Values QuickDraw 3D 1.6 itself printed for Quesa's math test (`SDK/Extras/Math Test/QD3D_1.6.txt`), to six
/// significant figures, for the inputs `Math Test.cp` gives.
@Suite struct MathTests {
    static let pi = Float.pi

    private func expect(_ m: Q3Matrix4x4, _ rows: [[Float]], tolerance: Float = 2e-6,
                        sourceLocation: SourceLocation = #_sourceLocation) {
        for (i, row) in rows.enumerated() {
            for (j, value) in row.enumerated() {
                let tolerance = max(tolerance, abs(value) * 5e-6)
                #expect(abs(m[i, j] - value) <= tolerance, "[\(i)][\(j)] is \(m[i, j]), not \(value)",
                        sourceLocation: sourceLocation)
            }
        }
    }

    private func expect(_ v: SIMD3<Float>, _ expected: SIMD3<Float>, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect((0..<3).allSatisfy { abs(v[$0] - expected[$0]) <= 2e-6 }, "\(v) is not \(expected)", sourceLocation: sourceLocation)
    }

    private func expect(_ q: Q3Quaternion, _ e: [Float], sourceLocation: SourceLocation = #_sourceLocation) {
        let values = [q.w, q.x, q.y, q.z]
        #expect(zip(values, e).allSatisfy { abs($0 - $1) <= 2e-6 }, "\(values) is not \(e)", sourceLocation: sourceLocation)
    }

    static let aboutPoint = Q3Matrix4x4.rotation(about: Q3Point3D(1, 2, 3), x: pi / 6, y: pi / 5, z: pi / 4)

    @Test func construction() {
        expect(.translation(Q3Vector3D(1, 2, 3)), [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [1, 2, 3, 1]])
        expect(.scale(Q3Vector3D(1, 2, 3)), [[1, 0, 0, 0], [0, 2, 0, 0], [0, 0, 3, 0], [0, 0, 0, 1]])
        expect(.rotation(.x, angle: Self.pi / 3), [[1, 0, 0, 0], [0, 0.5, 0.866025, 0], [0, -0.866025, 0.5, 0], [0, 0, 0, 1]])
        expect(.rotation(.y, angle: Self.pi / 3), [[0.5, 0, -0.866025, 0], [0, 1, 0, 0], [0.866025, 0, 0.5, 0], [0, 0, 0, 1]])
        expect(.rotation(.z, angle: Self.pi / 3), [[0.5, 0.866025, 0, 0], [-0.866025, 0.5, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]])
        expect(.rotation(x: Self.pi / 6, y: Self.pi / 5, z: Self.pi / 4), [
            [0.572061, 0.572061, -0.587785, 0], [-0.404559, 0.820186, 0.404509, 0],
            [0.713497, 0.00639007, 0.700629, 0], [0, 0, 0, 1],
        ])
        expect(Self.aboutPoint, [
            [0.572061, 0.572061, -0.587785, 0], [-0.404559, 0.820186, 0.404509, 0],
            [0.713497, 0.00639009, 0.700629, 0], [-0.903434, -0.231603, 0.676881, 1],
        ])
        let axis = Q3Vector3D(9, 12, 20) / 25
        let aboutAxis = Q3Matrix4x4.rotation(origin: Q3Point3D(1, 2, 3), axis: axis, angle: Self.pi / 3)
        expect(aboutAxis, [
            [0.5648, 0.77922, -0.271692, 0], [-0.60642, 0.6152, 0.503769, 0],
            [0.559692, -0.119769, 0.82, 0], [-0.0310359, 0.349687, -0.195846, 1],
        ])
        expect(aboutAxis.transform(vector: axis), axis)
        // An unnormalized axis is used as given.
        expect(.rotation(origin: Q3Point3D(1, 2, 3), axis: axis * 2, angle: Self.pi / 3), [
            [0.7592, 1.73124, -0.255384, 0], [-1.04004, 0.9608, 1.39154, 0],
            [1.40738, 0.144462, 1.78, 0], [-1.90127, -2.08623, -4.86769, 1],
        ], tolerance: 1e-5)
        let half = Self.pi / 6
        let quaternion = Q3Quaternion(w: Elementary_cos(half), x: Elementary_sin(half) * axis.x,
                                      y: Elementary_sin(half) * axis.y, z: Elementary_sin(half) * axis.z)
        expect(.rotation(quaternion), [
            [0.5648, 0.77922, -0.271692, 0], [-0.60642, 0.6152, 0.503769, 0], [0.559692, -0.119769, 0.82, 0], [0, 0, 0, 1],
        ])
    }

    @Test func determinantInverseAndProduct() {
        let scaled = Q3Matrix4x4.scale(Q3Vector3D(2, 3, 4)) * Self.aboutPoint
        expect(scaled, [
            [1.14412, 1.14412, -1.17557, 0], [-1.21368, 2.46056, 1.21353, 0],
            [2.85399, 0.0255604, 2.80252, 0], [-0.903434, -0.231603, 0.676881, 1],
        ])
        #expect(abs(scaled.determinant - 24) < 1e-4)
        let inverse = try! #require(scaled.inverse)
        expect(inverse, [
            [0.286031, -0.134853, 0.178374, 0], [0.286031, 0.273395, 0.00159752, 0],
            [-0.293893, 0.134836, 0.175157, 0], [0.523586, -0.14978, 0.0429588, 1],
        ])
        expect(scaled * inverse, [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]], tolerance: 1e-6)
        // Not affine: the general Gauss–Jordan path.
        let permuted = Q3Matrix4x4(elements: [0, 1, 0, 0, 0, 0, 2, 0, 0, 0, 0, 5, 10, 0, 0, 0])
        expect(try! #require(permuted.inverse), [[0, 0, 0, 0.1], [1, 0, 0, 0], [0, 0.5, 0, 0], [0, 0, 0.2, 0]])
        let singular = Q3Matrix4x4(elements: [1, 2, -1, 0, 2, 1, 3, 0, 0, -2, 3, 0, 0, 0, 5, 0])
        #expect(singular.inverse == nil)
        let general = Q3Matrix4x4(elements: [1, 2, 3, 4, 4, 5, 6, 7, 7, 8, 9, 10, 1, 3, 5, 7])
        #expect(abs(general.determinant) < 1e-3)

        let second = Q3Matrix4x4.rotation(about: Q3Point3D(1, 2, 3), x: Self.pi / 4, y: Self.pi / 6, z: Self.pi / 5)
        expect(second, [
            [0.700629, 0.509037, -0.5, 0], [-0.129596, 0.779875, 0.612372, 0],
            [0.701658, -0.364248, 0.612372, 0], [-1.54641, 1.02396, 0.438138, 1],
        ])
        expect(Self.aboutPoint * second, [
            [-0.085758, 0.951436, -0.29566, 0], [-0.105912, 0.286365, 0.952249, 0],
            [0.99067, 0.112977, 0.0762107, 0], [-1.67443, 0.136902, 1.16253, 1],
        ])
    }

    @Test func matrix3x3() {
        let m1 = Q3Matrix3x3.rotation(about: Q3Point2D(1, 2), angle: Self.pi / 6)
        let m2 = Q3Matrix3x3.rotation(about: Q3Point2D(1, 2), angle: Self.pi / 4)
        let expected: [[Float]] = [[0.258819, 0.965926, 0], [-0.965926, 0.258819, 0], [2.67303, 0.516436, 1]]
        let product = m1 * m2
        for i in 0..<3 {
            for j in 0..<3 { #expect(abs(product[i, j] - expected[i][j]) < 5e-6) }
        }
        let rotation = Q3Matrix3x3.rotation(about: Q3Point2D(1, 2), angle: Self.pi / 3)
        #expect(abs(rotation[2, 0] - 2.23205) < 1e-5 && abs(rotation[2, 1] - 0.133975) < 1e-5)
    }

    @Test func quaternions() {
        expect(Q3Quaternion(axis: Q3Vector3D(1, 0, 0), angle: Self.pi / 3), [0.866025, 0.5, 0, 0])
        let xyz = Q3Quaternion(x: Self.pi / 6, y: Self.pi / 5, z: Self.pi / 4)
        expect(xyz, [0.879329, 0.113188, 0.369965, 0.277661])
        expect(Q3Quaternion(matrix: .rotation(x: Self.pi / 6, y: Self.pi / 5, z: Self.pi / 4)), [0.879329, 0.113188, 0.369965, 0.277661])
        // The quaternion and the matrix agree.
        expect(Q3Matrix4x4.rotation(xyz), [
            [0.572061, 0.572061, -0.587785, 0], [-0.404559, 0.820186, 0.404509, 0],
            [0.713497, 0.00639007, 0.700629, 0], [0, 0, 0, 1],
        ], tolerance: 1e-6)
        // Multiplying applies the first rotation first.
        let x = Q3Quaternion(axis: Q3Vector3D(1, 0, 0), angle: Self.pi / 2)
        let z = Q3Quaternion(axis: Q3Vector3D(0, 0, 1), angle: Self.pi / 2)
        expect((x * z).transform(Q3Vector3D(0, 1, 0)), (Q3Matrix4x4.rotation(.x, angle: Self.pi / 2) * .rotation(.z, angle: Self.pi / 2))
            .transform(vector: Q3Vector3D(0, 1, 0)))
    }

    @Test func pointsAndVectors() {
        // A w of 0 or 1 isn't divided by.
        let projective = Q3Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 1), SIMD4(0, 0, 0, 0))
        expect(projective.transform(Q3Point3D(2, 4, 2)), Q3Point3D(1, 2, 1))
        expect(projective.transform(Q3Point3D(2, 4, 0)), Q3Point3D(2, 4, 0))
        expect(Q3Matrix4x4.translation(Q3Vector3D(1, 2, 3)).transform(vector: Q3Vector3D(1, 1, 1)), Q3Vector3D(1, 1, 1))
        #expect(Q3Math.normalize(Q3Vector3D.zero) == .zero)
        expect(Q3Math.normalize(Q3Vector3D(3, 0, 4)), Q3Vector3D(0.6, 0, 0.8))
        expect(Q3Math.crossProductTri(Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(1, 1, 0)), Q3Vector3D(0, 0, 1))
        // Row-vector matrices are the engine's column-vector matrices transposed.
        let engine = Self.aboutPoint.engineMatrix
        let p = Q3Point3D(0.3, -2, 5)
        expect(engine.transformPoint(p), Self.aboutPoint.transform(p))
        #expect(Q3Matrix4x4(engine: engine) == Self.aboutPoint)
    }

    @Test func bounds() {
        var box = Q3BoundingBox(points: [Q3Point3D(1, 2, 3), Q3Point3D(-1, 5, 0)])
        #expect(box.min == Q3Point3D(-1, 2, 0) && box.max == Q3Point3D(1, 5, 3) && !box.isEmpty)
        box.formUnion(.empty)
        #expect(box.max == Q3Point3D(1, 5, 3))
        let moved = box.transformed(by: .translation(Q3Vector3D(1, 1, 1)))
        #expect(moved.min == Q3Point3D(0, 3, 1))
        #expect(Q3BoundingBox(points: []).isEmpty)
    }
}

private func Elementary_cos(_ x: Float) -> Float { q3cos(x) }
private func Elementary_sin(_ x: Float) -> Float { q3sin(x) }

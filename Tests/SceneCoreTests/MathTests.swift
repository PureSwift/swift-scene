import Testing
@testable import SceneCore

func isClose(_ a: Float, _ b: Float, tolerance: Float = 1e-4) -> Bool { abs(a - b) <= tolerance }

func isClose(_ a: SIMD3<Float>, _ b: SIMD3<Float>, tolerance: Float = 1e-4) -> Bool {
    isClose(a.x, b.x, tolerance: tolerance) && isClose(a.y, b.y, tolerance: tolerance) && isClose(a.z, b.z, tolerance: tolerance)
}

func isClose(_ a: Matrix4x4, _ b: Matrix4x4, tolerance: Float = 1e-4) -> Bool {
    zip(a.columnMajorElements, b.columnMajorElements).allSatisfy { isClose($0, $1, tolerance: tolerance) }
}

@Suite struct QuaternionTests {

    @Test func rotatesAboutAxis() {
        let q = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        #expect(isClose(q.act(SIMD3(1, 0, 0)), SIMD3(0, 0, -1)))
        #expect(isClose(Matrix4x4(rotation: q).transformDirection(SIMD3(1, 0, 0)), SIMD3(0, 0, -1)))
    }

    @Test func productAppliesRightFirst() {
        let yaw = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        let pitch = Quaternion(angle: .pi / 2, around: SIMD3(1, 0, 0))
        let v = SIMD3<Float>(0, 0, -1)
        #expect(isClose((yaw * pitch).act(v), yaw.act(pitch.act(v))))
    }

    @Test(arguments: [
        SIMD3<Float>(0.3, -0.7, 1.1),
        SIMD3<Float>(-1.2, 0.4, 0),
        SIMD3<Float>(0, 0.5, -2.5),
    ])
    func eulerAnglesRoundTrip(_ angles: SIMD3<Float>) {
        let q = Quaternion(eulerAngles: angles)
        #expect(isClose(Quaternion(eulerAngles: q.eulerAngles).act(SIMD3(1, 2, 3)), q.act(SIMD3(1, 2, 3))))
    }

    @Test func eulerAnglesApplyInSceneKitsOrder() {
        // What a node of Apple's SceneKit has for an orientation.
        let q = Quaternion(eulerAngles: SIMD3(-0.4, 0.1, 0.7))
        #expect(abs(q.vector.dot(SIMD4(-0.2032, -0.0220, 0.3450, 0.9161)) - 1) < 1e-4)
        #expect(isClose(q.eulerAngles, SIMD3(-0.4, 0.1, 0.7)))
    }

    @Test func sceneKitQuarterTurnReadsBackOtherWay() {
        let q = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        #expect(isClose(q.eulerAngles(sceneKitReadBack: false).y, .pi / 2))
        #expect(isClose(q.eulerAngles(sceneKitReadBack: true).y, -.pi / 2))
    }

    @Test func rotationMatrixRoundTrip() {
        let q = Quaternion(angle: 2.1, around: SIMD3(1, -2, 0.5)).normalized
        let back = Quaternion(rotationMatrix: Matrix4x4(rotation: q))
        // q and -q are the same rotation.
        #expect(abs(back.vector.dot(q.vector)) > 0.9999)
    }

    @Test func slerpHalfway() {
        let a = Quaternion.identity, b = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        let half = Quaternion.slerp(from: a, to: b, t: 0.5)
        #expect(isClose(half.angle, .pi / 4))
    }

    @Test func fromToRotation() {
        let q = Quaternion(turning: SIMD3(1, 0, 0), to: SIMD3(0, 1, 0))
        #expect(isClose(q.act(SIMD3(1, 0, 0)), SIMD3(0, 1, 0)))
        let opposite = Quaternion(turning: SIMD3(0, 0, 1), to: SIMD3(0, 0, -1))
        #expect(isClose(opposite.act(SIMD3(0, 0, 1)), SIMD3(0, 0, -1)))
    }
}

@Suite struct MatrixTests {

    @Test func inverseOfTransform() throws {
        let m = Transform(scale: SIMD3(2, 3, 0.5), rotation: Quaternion(angle: 0.7, around: SIMD3(1, 1, 0)), translation: SIMD3(4, -2, 9)).matrix
        let inverse = try #require(m.inverted)
        #expect(isClose(m * inverse, .identity))
        #expect(isClose(m.determinant, 3))
    }

    @Test func singularHasNoInverse() {
        #expect(Matrix4x4(scale: SIMD3(1, 0, 1)).inverted == nil)
    }

    @Test func rowMajorIsTranspose() {
        let elements = (0..<16).map(Float.init)
        let m = Matrix4x4(rowMajor: elements)
        #expect(m[row: 0, column: 1] == 1)
        #expect(m[row: 1, column: 0] == 4)
        #expect(m.rowMajorElements == elements)
        #expect(Matrix4x4(columnMajor: elements) == m.transpose)
    }

    @Test func quickDraw3DTranslationIsInLastRow() {
        // A QD3D translation: identity with the offset in row 3, acting on row vectors.
        var rows = Matrix4x4.identity.columnMajorElements
        rows[12] = 5; rows[13] = 6; rows[14] = 7
        let m = Matrix4x4(quickDraw3D: rows)
        #expect(m.translation == SIMD3(5, 6, 7))
        #expect(m.transformPoint(.zero) == SIMD3(5, 6, 7))
        #expect(m.quickDraw3DElements == rows)
    }

    @Test func transformDecomposes() {
        let t = Transform(scale: SIMD3(1, 2, 3), rotation: Quaternion(angle: 1, around: SIMD3(0, 1, 0)), translation: SIMD3(1, 2, 3))
        let back = Transform(matrix: t.matrix)
        #expect(isClose(back.scale, t.scale))
        #expect(isClose(back.translation, t.translation))
        #expect(isClose(back.matrix, t.matrix))
    }

    @Test func transformTakesAMatrix() {
        var transform = Transform.identity
        transform.matrix = Matrix4x4(translation: SIMD3(1, 2, 3)) * Matrix4x4(scale: SIMD3(2, 3, 4))
        #expect(isClose(transform.scale, SIMD3(2, 3, 4)))
        #expect(isClose(transform.translation, SIMD3(1, 2, 3)))
    }

    @Test(arguments: [SIMD3<Float>(-1, 2, 3), SIMD3(1, -2, 3), SIMD3(1, 2, -3), SIMD3(-1, -2, -3)])
    func transformKeepsReflections(scale: SIMD3<Float>) {
        let t = Transform(scale: scale, rotation: Quaternion(angle: 1, around: SIMD3(0, 1, 0)), translation: SIMD3(1, 2, 3))
        let back = Transform(matrix: t.matrix)
        #expect(back.scale.x < 0)
        #expect(isClose(back.scale * back.scale, scale * scale))
        #expect(isClose(back.matrix, t.matrix))
    }

    @Test func lookAtLooksDownNegativeZ() {
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 5), target: .zero, up: SIMD3(0, 1, 0))
        #expect(isClose(view.transformPoint(.zero), SIMD3(0, 0, -5)))
    }

    @Test func perspectiveMapsNearAndFar() {
        let p = Matrix4x4.perspective(verticalFieldOfView: .pi / 2, aspectRatio: 1, near: 1, far: 10)
        #expect(isClose(p.projectPoint(SIMD3(0, 0, -1)).z, -1))
        #expect(isClose(p.projectPoint(SIMD3(0, 0, -10)).z, 1))
    }

    @Test("An infinite far plane maps the near plane to -1 and any distance short of 1, nearer first")
    func perspectiveWithoutFarPlane() throws {
        let p = Matrix4x4.perspective(verticalFieldOfView: .pi / 2, aspectRatio: 1, near: 0.01, far: .infinity)
        #expect(isClose(p.projectPoint(SIMD3(0, 0, -0.01)).z, -1))
        var last: Float = -1
        for distance: Float in [1, 100, 10_000, 1e6, 1e9, 1e20] {
            let z = p.projectPoint(SIMD3(0, 0, -distance)).z
            #expect(z < 1 && z >= last, "\(distance)")
            last = z
        }
        // Still a 24-bit depth below the cleared 1.
        #expect(last * 0.5 + 0.5 < 1 - 1 / Float(1 << 24))
        // It can be undone, for rays through the view.
        let point = SIMD3<Float>(3, -2, -500)
        #expect(isClose(try #require(p.inverted).projectPoint(p.projectPoint(point)), point, tolerance: 0.5))
        // Its frustum's far plane holds everything.
        #expect(Frustum(viewProjection: p).contains(SIMD3(0, 0, -1e9)))
    }
}

/// What RealityKit and SceneKit were measured to make of matrices no rotation and scale makes.
@Suite struct MatrixDecompositionTests {

    @Test func reflectionsNegateAllThreeScales() {
        for (axis, turn) in [(0, SIMD3<Float>(1, 0, 0)), (1, SIMD3(0, 1, 0)), (2, SIMD3(0, 0, 1))] {
            var scale = SIMD3<Float>(1, 2, 3)
            scale[axis].negate()
            let matrix = Matrix4x4(scale: scale)
            for parts in [Transform(matrix: matrix), Transform(averagingAxesOf: matrix)] {
                #expect(isClose(parts.scale, SIMD3(-1, -2, -3)))
                #expect(isClose(abs(parts.rotation.imag.dot(turn)), 1))
                #expect(isClose(parts.matrix, matrix))
            }
        }
    }

    @Test func shearedRotationsFollowTheFirstAxis() {
        let shear = Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(1, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))
        let parts = Transform(matrix: shear)
        #expect(isClose(parts.scale, SIMD3(1, Float(2).squareRoot(), 1)))
        #expect(isClose(parts.rotation.imag, .zero))
        let averaged = Transform(averagingAxesOf: shear)
        #expect(isClose(averaged.scale, parts.scale))
        #expect(isClose(averaged.rotation.imag, SIMD3(0, 0, -0.1874), tolerance: 1e-3))
    }

    @Test func flattenedMatricesKeepTheirRotation() {
        let rotation = Quaternion(angle: 0.7, around: SIMD3(1, 2, 3).normalized)
        for flat in 0..<3 {
            var scale = SIMD3<Float>(1, 2, 3)
            scale[flat] = 0
            let parts = Transform(matrix: Transform(scale: scale, rotation: rotation).matrix)
            #expect(isClose(parts.scale, scale))
            #expect(isClose(parts.rotation.imag, rotation.imag))
        }
        #expect(Transform(matrix: Matrix4x4(scale: .zero)).rotation == .identity)
    }
}

@Suite struct BoundsTests {

    @Test func theEmptyBoxIsAboutTheOrigin() {
        #expect(BoundingBox.empty.center == .zero)
        #expect(BoundingBox.empty.extents == .zero)
    }

    @Test func boxUnionAndTransform() {
        var box = BoundingBox.empty
        #expect(box.isEmpty)
        box.formUnion(SIMD3(-1, -1, -1))
        box.formUnion(SIMD3(1, 1, 1))
        #expect(box.extents == SIMD3(2, 2, 2))
        let moved = box.transformed(by: Matrix4x4(translation: SIMD3(10, 0, 0)) * Matrix4x4(rotation: Quaternion(angle: .pi / 4, around: SIMD3(0, 1, 0))))
        #expect(isClose(moved.center, SIMD3(10, 0, 0)))
        #expect(isClose(moved.extents.x, 2 * 2.0.squareRoot().asFloat))
    }

    @Test func rayHitsBoxSphereAndTriangle() {
        let ray = Ray(origin: SIMD3(0, 0, 5), direction: SIMD3(0, 0, -1))
        #expect(ray.intersection(with: BoundingBox(min: SIMD3(repeating: -1), max: SIMD3(repeating: 1))) == 4)
        #expect(ray.intersection(with: BoundingSphere(center: .zero, radius: 2)) == 3)
        let hit = ray.intersection(withTriangle: SIMD3(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(0, 1, 0))
        #expect(hit?.distance == 5)
        #expect(ray.intersection(withTriangle: SIMD3(2, 2, 0), SIMD3(3, 2, 0), SIMD3(2, 3, 0)) == nil)
    }

    @Test func frustumCulls() {
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 5), target: .zero, up: SIMD3(0, 1, 0))
        let projection = Matrix4x4.perspective(verticalFieldOfView: .pi / 3, aspectRatio: 1, near: 0.1, far: 100)
        let frustum = Frustum(viewProjection: projection * view)
        #expect(frustum.contains(.zero))
        #expect(frustum.intersects(BoundingBox(min: SIMD3(repeating: -1), max: SIMD3(repeating: 1))))
        #expect(!frustum.intersects(BoundingBox(min: SIMD3(50, 0, 0), max: SIMD3(51, 1, 1))))
        #expect(!frustum.intersects(BoundingSphere(center: SIMD3(0, 0, 10), radius: 1)))
    }
}

private extension Double {
    var asFloat: Float { Float(self) }
}

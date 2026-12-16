import SceneReality
import Testing

/// Code as it's written for RealityKit, with simd's names alone: what compiles here compiles there.
@MainActor
@Suite("Rotations and matrices are simd's")
struct SIMDTests {

    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { simd_distance(a, b) < 1e-5 }

    @Test("An entity's are set and read by simd's names")
    func entities() {
        let entity = Entity()
        let quarter = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])
        entity.orientation = quarter
        entity.transform.rotation *= quarter
        let turned: simd_quatf = entity.orientation(relativeTo: nil)
        #expect(close(turned.act([1, 0, 0]), [-1, 0, 0]))
        entity.setOrientation(quarter.inverse * turned, relativeTo: nil)
        #expect(close(entity.orientation.act([1, 0, 0]), [0, 0, -1]))
        #expect(close(simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), turned, 0.5).act([1, 0, 0]), [0, 0, -1]))

        entity.transform = Transform(scale: .one, rotation: quarter, translation: [1, 2, 3])
        let matrix: simd_float4x4 = entity.transformMatrix(relativeTo: nil)
        let undone: float4x4 = matrix.inverse * entity.transform.matrix
        #expect(close(SIMD3(undone.columns.3.x, undone.columns.3.y, undone.columns.3.z), .zero))
        entity.transform.matrix = simd_mul(matrix, matrix_identity_float4x4)
        #expect(close(entity.position, [1, 2, 3]))
    }

    @Test("A matrix's elements are found by column, then row")
    func elements() {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = [1, 2, 3, 1]
        #expect(matrix[3, 1] == 2)
        #expect(matrix[1, 3] == 0)
        #expect(matrix[3] == [1, 2, 3, 1])
        #expect(simd_float4x4(rows: [[1, 0, 0, 1], [0, 1, 0, 2], [0, 0, 1, 3], [0, 0, 0, 1]]) == matrix)
        #expect(matrix * SIMD4<Float>(0, 0, 0, 1) == [1, 2, 3, 1])
    }

    @Test("Rotations animate, and a matrix places an anchor")
    func animations() throws {
        let turn = simd_quatf(angle: 1, axis: [0, 0, 1])
        var animation = FromToByAnimation<simd_quatf>(to: turn)
        animation.fromValue = simd_quatf(angle: 0, axis: [0, 0, 1])
        #expect(animation.toValue == turn)
        _ = SampledAnimation<simd_quatf>(frames: [turn, turn.inverse], frameInterval: 1)
        var place = matrix_identity_float4x4
        place.columns.3.x = 4
        #expect(AnchorEntity(world: place).position == [4, 0, 0])
    }
}

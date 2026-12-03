import Testing
@testable import SceneCore

@Suite struct CameraEyeTests {

    private let view = Matrix4x4.lookAt(eye: SIMD3(1, 2, 3), target: .zero, up: SIMD3(0, 1, 0))

    @Test func aPerspectiveEyeIsThePosition() {
        let camera = CameraUniforms(viewMatrix: view, projectionMatrix: .perspective(
            verticalFieldOfView: 1, aspectRatio: 1, near: 0.1, far: 100))
        let eye = camera.eye
        #expect(eye.w == 1)
        #expect((eye.xyz - SIMD3(1, 2, 3)).length < 1e-4)
    }

    @Test func anOrthographicEyeIsTheDirectionBack() {
        let camera = CameraUniforms(viewMatrix: view, projectionMatrix: .orthographic(
            left: -1, right: 1, bottom: -1, top: 1, near: 0.1, far: 100))
        let eye = camera.eye
        #expect(eye.w == 0)
        #expect((eye.xyz - SIMD3<Float>(1, 2, 3).normalized).length < 1e-4)
    }
}

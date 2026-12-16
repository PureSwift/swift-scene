import Testing
import SceneCore

/// Where lights' shadow maps look from, and what they cover.
@Suite("Shadow projections")
struct ShadowProjectionTests {

    /// A light at a place shining one way.
    private func light(_ kind: LightDescriptor.Kind, at position: SIMD3<Float> = .zero, shining direction: SIMD3<Float>,
                       castsShadow: Bool = true, maximumDistance: Float = 0) -> LightInstance {
        var descriptor = LightDescriptor(kind: kind, castsShadow: castsShadow, spotOuterAngle: 60)
        descriptor.shadowMaximumDistance = maximumDistance
        let up: SIMD3<Float> = abs(direction.y) > 0.99 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
        let view = Matrix4x4.lookAt(eye: position, target: position + direction, up: up)
        return LightInstance(light: descriptor, worldTransform: view.inverted ?? .identity)
    }

    private let camera = CameraUniforms(
        viewMatrix: .lookAt(eye: SIMD3(0, 3, 4), target: .zero, up: SIMD3(0, 1, 0)),
        projectionMatrix: .perspective(verticalFieldOfView: .pi / 3, aspectRatio: 1, near: 0.1, far: 100))

    /// A floor ten metres across, its top at 0, and a cube a metre across floating a metre above it.
    private let casters = BoundingBox(min: SIMD3(-5, -0.1, -5), max: SIMD3(5, 0, 5))
        .union(BoundingBox(min: SIMD3(-0.5, 1, -0.5), max: SIMD3(0.5, 2, 0.5)))

    /// A point in a projection's normalized device coordinates.
    private func project(_ point: SIMD3<Float>, _ projection: ShadowProjection) -> SIMD3<Float> {
        let clip = projection.viewProjection * SIMD4(point, 1)
        return clip.xyz / clip.w
    }

    private func inside(_ p: SIMD3<Float>) -> Bool {
        abs(p.x) <= 1 && abs(p.y) <= 1 && abs(p.z) <= 1
    }

    @Test("A directional light's map takes in every caster, and what's under the cube is deeper than its top")
    func directional() throws {
        let sun = light(.directional, shining: SIMD3(0, -1, 0))
        let projection = try #require(ShadowProjection.make(for: sun, camera: camera, casters: casters, resolution: 1024))
        #expect(!projection.isPerspective)
        for corner in casters.corners { #expect(inside(project(corner, projection))) }
        let floor = project(SIMD3(0, 0, 0), projection), top = project(SIMD3(0, 2, 0), projection)
        #expect(abs(floor.x - top.x) < 1e-4 && abs(floor.y - top.y) < 1e-4)
        #expect(floor.z > top.z)
        // Ten metres and a bit, square, over 1024 texels.
        #expect(abs(projection.texelSize - 10 * 1.02 / 1024) < 1e-3)
    }

    @Test("A maximum distance keeps a directional light's map to what the camera sees that near, whatever its far plane",
          arguments: [100, Float.infinity])
    func maximumDistance(far: Float) throws {
        let sun = light(.directional, shining: SIMD3(0, -1, 0), maximumDistance: 2)
        var camera = camera
        camera.projectionMatrix = .perspective(verticalFieldOfView: .pi / 3, aspectRatio: 1, near: 0.1, far: far)
        let projection = try #require(ShadowProjection.make(for: sun, camera: camera, casters: casters, resolution: 1024))
        // A metre and a half down the camera's view is in it; the origin, five metres off, isn't.
        let seen = SIMD3<Float>(0, 3, 4) + (SIMD3<Float>(0, -3, -4) / 5) * 1.5
        #expect(inside(project(seen, projection)))
        #expect(!inside(project(.zero, projection)))
        #expect(projection.texelSize < 10.0 / 1024)
    }

    @Test("A spot light's map looks down its cone, out to its farthest caster")
    func spot() throws {
        let lamp = light(.spot, at: SIMD3(0, 4, 0), shining: SIMD3(0, -1, 0))
        let projection = try #require(ShadowProjection.make(for: lamp, camera: camera, casters: casters, resolution: 1024))
        #expect(projection.isPerspective)
        let floor = project(.zero, projection), top = project(SIMD3(0, 2, 0), projection)
        #expect(inside(floor) && inside(top))
        #expect(floor.z > top.z)
        // Four metres across from four metres up is 45°, outside a 60° cone's 30°.
        #expect(!inside(project(SIMD3(4, 0, 0), projection)))
    }

    @Test("Omni lights, lights that cast no shadows, and scenes with nothing to cast them have no map")
    func none() {
        #expect(ShadowProjection.make(for: light(.omni, shining: SIMD3(0, -1, 0)), camera: camera, casters: casters,
                                      resolution: 1024) == nil)
        #expect(ShadowProjection.make(for: light(.directional, shining: SIMD3(0, -1, 0), castsShadow: false),
                                      camera: camera, casters: casters, resolution: 1024) == nil)
        #expect(ShadowProjection.make(for: light(.directional, shining: SIMD3(0, -1, 0)), camera: camera,
                                      casters: .empty, resolution: 1024) == nil)
    }
}

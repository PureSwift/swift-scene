import SceneCore

/// Something drawn over a scene to look into it, as edges. Not RealityKit's.
@_spi(SceneRealityEngine)
public struct DebugShape {
    let mesh: MeshResource
    let color: SIMD4<Float>
    let place: Matrix4x4

    public init(_ mesh: MeshResource, color: SIMD4<Float>, at place: Matrix4x4) {
        self.mesh = mesh
        self.color = color
        self.place = place
    }

    @MainActor
    func drawCalls(filled: Bool = false) -> [DrawCall] {
        var material = MaterialDescriptor(lightingModel: .unlit, diffuse: .color(color))
        if !filled { material.isWireframe = true }
        material.isDoubleSided = true
        material.isToneMapped = false
        return mesh.mesh.submeshes.indices.map {
            DrawCall(meshKey: mesh.key, mesh: mesh.mesh, submeshIndex: $0, material: material, worldTransform: place, opacity: 1, castsShadow: false)
        }
    }
}

extension RealityFrameEncoder {

    /// What a view's debug options draw.
    @MainActor
    var debugDrawCalls: [DrawCall] {
        var calls: [DrawCall] = []
        if debugOptions.contains(.showPhysics) {
            calls += scene.simulations.flatMap(\.debugShapes).flatMap { $0.drawCalls() }
        }
        if debugOptions.contains(.showWorldOrigin) { calls += Self.axes(at: .identity, length: 1) }
        if debugOptions.contains(.showAnchorOrigins) {
            for anchor in scene.anchors where anchor.isActive { calls += Self.axes(at: anchor.worldMatrix, length: 0.1) }
        }
        return calls
    }

    private static let axis = MeshResource.generateBox(size: 1)

    /// x in red, y in green and z in blue, from a place, whatever its scale.
    @MainActor
    private static func axes(at place: Matrix4x4, length: Float) -> [DrawCall] {
        let bare = Transform(matrix: place), still = Transform(rotation: bare.rotation, translation: bare.translation).matrix
        return (0 ..< 3).flatMap { index -> [DrawCall] in
            var size = SIMD3<Float>(repeating: length / 50), middle = SIMD3<Float>.zero, color = SIMD4<Float>(0, 0, 0, 1)
            size[index] = length
            middle[index] = length / 2
            color[index] = 1
            return DebugShape(axis, color: color, at: still * Transform(scale: size, translation: middle).matrix).drawCalls(filled: true)
        }
    }
}

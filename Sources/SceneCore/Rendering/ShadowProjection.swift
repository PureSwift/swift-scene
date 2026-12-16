/// Where a light's shadow map looks from and what it covers, for a renderer to draw the map and look it up.
///
/// A directional light's map is orthographic: it covers what the camera sees up to the light's maximum shadow
/// distance, or, with none, everything that casts a shadow, and reaches back toward the light to take in every
/// caster in between. A spot light's is perspective, through its outer cone, out to its range, or with none, to its
/// farthest caster. Omni and ambient lights have none.
public struct ShadowProjection: Hashable, Sendable {

    /// The light's view and projection, to OpenGL's clip space.
    public var viewProjection: Matrix4x4

    /// Whether the projection is perspective: a spot light's.
    public var isPerspective: Bool

    /// The width of one of the map's texels in the world: everywhere, for an orthographic map; a metre from the
    /// light, for a perspective one, its width growing with the distance.
    public var texelSize: Float

    public init(viewProjection: Matrix4x4, isPerspective: Bool, texelSize: Float) {
        self.viewProjection = viewProjection
        self.isPerspective = isPerspective
        self.texelSize = texelSize
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(viewProjection)
        hasher.combine(isPerspective)
        hasher.combine(texelSize)
    }

    /// The projection of a light's shadow map `resolution` texels across, seen with a camera, over the bounds of what
    /// casts shadows in the world; nil when the light casts none or nothing it could shade is in reach.
    public static func make(for light: LightInstance, camera: CameraUniforms, casters: BoundingBox,
                            resolution: Int) -> ShadowProjection? {
        guard light.light.drawsShadows, !casters.isEmpty, resolution > 0 else { return nil }
        switch light.light.kind {
        case .directional:
            return directional(light, camera: camera, casters: casters, resolution: Float(resolution))
        case .spot:
            return spot(light, casters: casters, resolution: Float(resolution))
        case .ambient, .omni:
            return nil
        }
    }

    private static func directional(_ light: LightInstance, camera: CameraUniforms, casters: BoundingBox,
                                    resolution: Float) -> ShadowProjection? {
        let direction = light.direction
        let up: SIMD3<Float> = abs(direction.y) > 0.99 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
        let view = Matrix4x4.lookAt(eye: .zero, target: direction, up: up)
        func inLight(_ points: [SIMD3<Float>]) -> BoundingBox {
            BoundingBox(points: points.map { (view * SIMD4($0, 1)).xyz })
        }
        let casterBox = inLight(casters.corners)
        let receivers = light.light.shadowMaximumDistance > 0
            ? viewedPoints(camera, upTo: light.light.shadowMaximumDistance) : casters.corners
        let receiverBox = inLight(receivers)
        // Across the light, what receives and what casts overlap; along it, the map reaches from the caster nearest
        // the light to the receiver farthest from it. The light looks down its view's -z.
        let low = SIMD2(max(casterBox.min.x, receiverBox.min.x), max(casterBox.min.y, receiverBox.min.y))
        let high = SIMD2(min(casterBox.max.x, receiverBox.max.x), min(casterBox.max.y, receiverBox.max.y))
        guard low.x <= high.x, low.y <= high.y else { return nil }
        let nearest = max(casterBox.max.z, receiverBox.max.z)
        let farthest = receiverBox.min.z
        let margin = max((nearest - farthest) * 0.01, 0.01)
        // Square, and moved in whole texels, so its texels stay put on the world as the camera moves.
        let size = max(max(high.x - low.x, high.y - low.y), 0.01) * 1.02
        let texel = size / resolution
        let middle = (low + high) / 2
        let center = SIMD2((middle.x / texel).rounded() * texel, (middle.y / texel).rounded() * texel)
        let projection = Matrix4x4.orthographic(left: center.x - size / 2, right: center.x + size / 2,
                                                bottom: center.y - size / 2, top: center.y + size / 2,
                                                near: -nearest - margin, far: -farthest + margin)
        return ShadowProjection(viewProjection: projection * view, isPerspective: false, texelSize: texel)
    }

    private static func spot(_ light: LightInstance, casters: BoundingBox, resolution: Float) -> ShadowProjection? {
        let position = light.position
        let direction = light.direction
        let up: SIMD3<Float> = abs(direction.y) > 0.99 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
        let view = Matrix4x4.lookAt(eye: position, target: position + direction, up: up)
        let reach = casters.corners.map { ($0 - position).length }.max() ?? 0
        let range = light.light.attenuationEndDistance
        let far = range > 0 ? min(range, reach) : reach
        guard far > 0 else { return nil }
        let near = max(far / 1000, 0.01)
        guard far > near else { return nil }
        let angle = min(light.light.spotOuterAngle + 2, 170) * .pi / 180
        let projection = Matrix4x4.perspective(verticalFieldOfView: angle, aspectRatio: 1, near: near, far: far * 1.01)
        return ShadowProjection(viewProjection: projection * view, isPerspective: true,
                                texelSize: 2 * Elementary.tan(angle / 2) / resolution)
    }

    /// The corners of what a camera sees, from its near plane out to a distance, or its far plane if that's nearer.
    static func viewedPoints(_ camera: CameraUniforms, upTo distance: Float) -> [SIMD3<Float>] {
        guard let inverse = camera.viewProjectionMatrix.inverted else { return [] }
        let world = camera.viewMatrix.inverted ?? .identity
        let eye = world.translation
        let forward = (world * SIMD4(0, 0, -1, 0)).xyz.normalized
        func unproject(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float>? {
            let p = inverse * SIMD4(x, y, z, 1)
            return abs(p.w) > 1e-12 ? p.xyz / p.w : nil
        }
        var points: [SIMD3<Float>] = []
        for (x, y) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
            guard let near = unproject(x, y, -1), let middle = unproject(x, y, 0) else { continue }
            let ray = middle - near
            let along = ray.dot(forward)
            guard along > 1e-9 else { continue }
            var depth = distance
            let nearDepth = (near - eye).dot(forward)
            // A far plane nearer than the distance ends what's seen there; an infinite one unprojects to nothing
            // beyond the near plane, and doesn't.
            if let far = unproject(x, y, 1) {
                let farDepth = (far - eye).dot(forward)
                if farDepth.isFinite, farDepth > nearDepth { depth = min(depth, farDepth) }
            }
            points.append(near)
            points.append(near + ray * (max(depth - nearDepth, 0) / along))
        }
        return points
    }
}

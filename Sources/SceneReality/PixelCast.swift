import SceneCore

/// Where a cast met what's drawn, as RealityKit's `PixelCastHit`.
public struct PixelCastHit: Equatable, @unchecked Sendable {
    public let entity: Entity
    /// Which way the surface faces there, in world space.
    public let normal: SIMD3<Float>
    /// In world space.
    public let position: SIMD3<Float>
    /// Which of its model's parts, in order.
    public let meshPart: UInt64
    /// Which of the part's instances; 0 without any.
    public let instance: UInt32
    /// Which of the part's triangles.
    public let primitive: UInt32
    /// How near the place is to each of the triangle's corners.
    public let barycentric: SIMD3<Float>?

    public static func == (a: PixelCastHit, b: PixelCastHit) -> Bool {
        a.entity === b.entity && a.normal == b.normal && a.position == b.position && a.meshPart == b.meshPart
            && a.instance == b.instance && a.primitive == b.primitive && a.barycentric == b.barycentric
    }
}

extension Scene {

    /// The nearest place that a ray meets the scene's models as they're posed now, whether or not they've collision shapes.
    /// Triangles are met from either side. What shaders move or cut away is met where the mesh has it.
    public func pixelCast(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float = 100) async throws -> PixelCastHit? {
        nearestSurface(from: origin, along: direction.normalized, within: length)
    }

    public func pixelCast(from startPosition: SIMD3<Float>, to endPosition: SIMD3<Float>) async throws -> PixelCastHit? {
        let way = endPosition - startPosition
        return nearestSurface(from: startPosition, along: way.normalized, within: way.length)
    }

    func nearestSurface(from origin: SIMD3<Float>, along direction: SIMD3<Float>, within length: Float) -> PixelCastHit? {
        guard direction.length > 0.5, length > 0 else { return nil }
        var nearest: (hit: PixelCastHit, distance: Float)?
        for root in roots {
            root.visitEnabled { entity in
                guard entity.isActive, let model = entity.components[ModelComponent.self] else { return }
                let mesh = entity.drawnMesh(model.mesh).mesh, world = entity.worldMatrix, positions = mesh.positions
                let instances = entity.components[MeshInstancesComponent.self]
                for (part, submesh) in mesh.submeshes.enumerated() where submesh.primitive == .triangles {
                    let places = instances?[partIndex: part]?.data.transforms.map { world * $0 } ?? [world]
                    for (instance, place) in places.enumerated() {
                        // In the model's space, where a step along the ray is as long as it is in the world's.
                        guard let toModel = place.inverted else { continue }
                        let start = toModel.transformPoint(origin), way = toModel.transformDirection(direction)
                        for first in stride(from: submesh.range.lowerBound, to: submesh.range.upperBound - 2, by: 3) {
                            let corners = (0..<3).map { positions[mesh.indices?[first + $0] ?? first + $0] }
                            let u = corners[1] - corners[0], v = corners[2] - corners[0]
                            let across = way.cross(v), facing = u.dot(across)
                            guard abs(facing) > 1e-12 else { continue }
                            let from = start - corners[0], b = from.dot(across) / facing
                            let up = from.cross(u), c = way.dot(up) / facing, distance = v.dot(up) / facing
                            guard b >= 0, c >= 0, b + c <= 1, distance >= 0, distance <= min(length, nearest?.distance ?? length) else { continue }
                            // A normal's turned as planes are, by the inverse's transpose.
                            let normal = toModel.transpose.transformDirection(u.cross(v)).normalized
                            nearest = (PixelCastHit(entity: entity, normal: normal, position: origin + direction * distance, meshPart: UInt64(part),
                                                    instance: UInt32(instance), primitive: UInt32((first - submesh.range.lowerBound) / 3),
                                                    barycentric: SIMD3(1 - b - c, b, c)), distance)
                        }
                    }
                }
            }
        }
        return nearest?.hit
    }
}

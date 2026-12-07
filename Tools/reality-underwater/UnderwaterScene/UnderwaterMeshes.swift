import Foundation
import SceneReality

/// The demo's models, made in code with `MeshDescriptor`s, so the demo needs no asset files.
@MainActor
enum UnderwaterMeshes {

    /// The height of the sand at a point: low dunes.
    static func sandHeight(x: Float, z: Float) -> Float {
        0.12 * sin(x * 0.45 + 0.6) * cos(z * 0.37) + 0.06 * sin(x * 1.3 + z * 0.9) - 0.05
    }

    /// A square of sand `size` across, centred on the origin, in a grid of `cells` by `cells`.
    static func sand(size: Float = 40, cells: Int = 80) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        let step = size / Float(cells)
        for row in 0...cells {
            for column in 0...cells {
                let x = -size / 2 + Float(column) * step
                let z = -size / 2 + Float(row) * step
                positions.append(SIMD3(x, sandHeight(x: x, z: z), z))
                coordinates.append(SIMD2(Float(column) / Float(cells), Float(row) / Float(cells)))
            }
        }
        var indices: [UInt32] = []
        let width = UInt32(cells + 1)
        for row in 0..<UInt32(cells) {
            for column in 0..<UInt32(cells) {
                let a = row * width + column, b = a + 1, c = a + width, d = c + 1
                // Counter-clockwise seen from above.
                indices += [a, c, b, b, c, d]
            }
        }
        var descriptor = MeshDescriptor(name: "sand")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(coordinates)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }

    /// A seaweed blade: a ribbon `height` tall from its root at the origin, narrowing and rippling toward the tip.
    /// Its u runs across, v up.
    static func seaweed(height: Float, width: Float, segments: Int = 18) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        for index in 0...segments {
            let along = Float(index) / Float(segments)
            let y = along * height
            let half = width * 0.5 * (1 - 0.75 * along) * (0.85 + 0.15 * sin(along * 19))
            let twist = along * 1.4
            let across = SIMD3<Float>(cos(twist), 0, sin(twist)) * half
            positions += [SIMD3(0, y, 0) - across, SIMD3(0, y, 0) + across]
            coordinates += [SIMD2(0, along), SIMD2(1, along)]
        }
        var front: [UInt32] = []
        for index in 0..<UInt32(segments) {
            let a = index * 2, b = a + 1, c = a + 2, d = a + 3
            front += [a, b, c, c, b, d]
        }
        // Both sides, each lit from its own side.
        var descriptor = MeshDescriptor(name: "seaweed")
        let count = UInt32(positions.count)
        descriptor.positions = MeshBuffers.Positions(positions + positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(coordinates + coordinates)
        var back: [UInt32] = []
        for triangle in stride(from: 0, to: front.count, by: 3) {
            back += [front[triangle] + count, front[triangle + 2] + count, front[triangle + 1] + count]
        }
        descriptor.primitives = .triangles(front + back)
        return try MeshResource.generate(from: [descriptor])
    }

    /// A small fish about 0.3 m long, its nose toward -z, as `look(at:)` turns an entity: a body of rings, taller than
    /// wide, and a forked tail. Its u runs nose to tail, v belly to back.
    static func fish() throws -> MeshResource {
        let rings = 14, sides = 12
        let nose: Float = -0.15, tailBase: Float = 0.11
        var positions: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        for ring in 0...rings {
            let t = Float(ring) / Float(rings)
            let z = nose + (tailBase - nose) * t
            // Round at the nose, fullest a third of the way, narrow at the tail.
            let radius = 0.034 * pow(sin(Float.pi * pow(t, 0.7)), 0.85) + 0.003
            for side in 0...sides {
                let angle = Float(side) / Float(sides) * 2 * .pi
                positions.append(SIMD3(sin(angle) * radius * 0.5, cos(angle) * radius * 1.35, z))
                coordinates.append(SIMD2(t * 0.85, 0.5 + 0.5 * cos(angle)))
            }
        }
        var indices: [UInt32] = []
        let stride = UInt32(sides + 1)
        for ring in 0..<UInt32(rings) {
            for side in 0..<UInt32(sides) {
                let a = ring * stride + side, b = a + 1, c = a + stride, d = c + 1
                indices += [a, c, b, b, c, d]
            }
        }
        // The tail: a fork of two fins, each side its own triangle so both faces show.
        let base = UInt32(positions.count)
        let tail: [SIMD3<Float>] = [
            SIMD3(0, 0, tailBase - 0.01), SIMD3(0, 0.065, tailBase + 0.09), SIMD3(0, 0.012, tailBase + 0.06),
            SIMD3(0, -0.012, tailBase + 0.06), SIMD3(0, -0.065, tailBase + 0.09),
        ]
        positions += tail
        coordinates += [SIMD2(0.86, 0.5), SIMD2(1, 1), SIMD2(1, 0.6), SIMD2(1, 0.4), SIMD2(1, 0)]
        for fin in [(1, 2), (3, 4)] as [(UInt32, UInt32)] {
            indices += [base, base + fin.0, base + fin.1, base, base + fin.1, base + fin.0]
        }
        // A dorsal fin along the back.
        let dorsal = UInt32(positions.count)
        positions += [SIMD3(0, 0.05, -0.06), SIMD3(0, 0.085, -0.01), SIMD3(0, 0.045, 0.05)]
        coordinates += [SIMD2(0.3, 1), SIMD2(0.5, 1), SIMD2(0.7, 1)]
        indices += [dorsal, dorsal + 1, dorsal + 2, dorsal, dorsal + 2, dorsal + 1]

        var descriptor = MeshDescriptor(name: "fish")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(coordinates)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }

    /// An octopus resting on the floor at the origin: a mantle above, eight arms spreading from under it and curling
    /// at their tips. u is how far along an arm a point is (0 on the head), v which arm.
    static func octopus() throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        // The mantle: a sphere, taller than wide, leaning back.
        let latitudes = 14, longitudes = 18
        for latitude in 0...latitudes {
            let polar = Float(latitude) / Float(latitudes) * .pi
            for longitude in 0...longitudes {
                let azimuth = Float(longitude) / Float(longitudes) * 2 * .pi
                let unit = SIMD3<Float>(sin(polar) * cos(azimuth), cos(polar), sin(polar) * sin(azimuth))
                let lean = max(unit.y, 0) * 0.08
                positions.append(SIMD3(unit.x * 0.17, 0.4 + unit.y * 0.22, unit.z * 0.17 + lean))
                coordinates.append(SIMD2(0, 0))
            }
        }
        let row = UInt32(longitudes + 1)
        for latitude in 0..<UInt32(latitudes) {
            for longitude in 0..<UInt32(longitudes) {
                let a = latitude * row + longitude, b = a + 1, c = a + row, d = c + 1
                indices += [a, b, c, c, b, d]
            }
        }

        // Eight arms: tubes along a curve from under the mantle out over the floor, curling up at the tip.
        let arms = 8, rings = 24, sides = 8
        for arm in 0..<arms {
            let heading = (Float(arm) + 0.5) / Float(arms) * 2 * .pi
            let outward = SIMD3<Float>(cos(heading), 0, sin(heading))
            let sideways = SIMD3<Float>(-sin(heading), 0, cos(heading))
            func centre(_ s: Float) -> SIMD3<Float> {
                let reach = 0.08 + 0.62 * s
                let curl = max(s - 0.75, 0) * 4
                let height = 0.26 * (1 - s) * (1 - s) + 0.03 + curl * curl * 0.08
                let swing = sin(s * 3 + Float(arm)) * 0.06 * s
                return outward * (reach - curl * curl * 0.05) + sideways * swing + SIMD3(0, height, 0)
            }
            let start = UInt32(positions.count)
            for ring in 0...rings {
                let s = Float(ring) / Float(rings)
                let point = centre(s)
                let ahead = centre(min(s + 0.01, 1))
                let behind = centre(max(s - 0.01, 0))
                let tangent = (ahead - behind).normalized
                let normal = SIMD3<Float>(0, 1, 0).cross(tangent).normalized
                let binormal = tangent.cross(normal)
                let radius = 0.05 * (1 - s) + 0.006
                for side in 0...sides {
                    let angle = Float(side) / Float(sides) * 2 * .pi
                    positions.append(point + (normal * cos(angle) + binormal * sin(angle)) * radius)
                    coordinates.append(SIMD2(max(s, 0.002), Float(arm) / Float(arms)))
                }
            }
            let stride = UInt32(sides + 1)
            for ring in 0..<UInt32(rings) {
                for side in 0..<UInt32(sides) {
                    let a = start + ring * stride + side, b = a + 1, c = a + stride, d = c + 1
                    indices += [a, b, c, c, b, d]
                }
            }
        }

        var descriptor = MeshDescriptor(name: "octopus")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(coordinates)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }

    /// A lumpy rock about `size` across, sitting on the origin.
    static func rock(size: Float, seed: Float) throws -> MeshResource {
        let latitudes = 10, longitudes = 14
        var positions: [SIMD3<Float>] = []
        for latitude in 0...latitudes {
            let polar = Float(latitude) / Float(latitudes) * .pi
            for longitude in 0...longitudes {
                let azimuth = Float(longitude % longitudes) / Float(longitudes) * 2 * .pi
                let unit = SIMD3<Float>(sin(polar) * cos(azimuth), cos(polar), sin(polar) * sin(azimuth))
                let lumps = 1 + 0.18 * sin(unit.x * 5 + seed) * cos(unit.z * 4 + seed * 1.7) + 0.08 * sin(unit.y * 9 + seed)
                var point = unit * lumps * size * 0.5
                point.y = point.y * 0.6 + size * 0.15
                positions.append(point)
            }
        }
        var indices: [UInt32] = []
        let row = UInt32(longitudes + 1)
        for latitude in 0..<UInt32(latitudes) {
            for longitude in 0..<UInt32(longitudes) {
                let a = latitude * row + longitude, b = a + 1, c = a + row, d = c + 1
                indices += [a, b, c, c, b, d]
            }
        }
        var descriptor = MeshDescriptor(name: "rock")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }
}

import Testing
@testable import SceneCore

@Suite struct RayTracingTests {
    /// A small linear congruential generator, so the tests see the same scene on every run.
    struct Generator {
        var state: UInt64
        mutating func next() -> Float {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float(state >> 40) / Float(1 << 24)
        }
        mutating func point(in extent: Float) -> SIMD3<Float> {
            SIMD3(next(), next(), next()) * 2 * extent - extent
        }
    }

    static func soup(count: Int, seed: UInt64) -> [Triangle] {
        var generator = Generator(state: seed)
        return (0..<count).map { _ in
            let center = generator.point(in: 5)
            return Triangle(center + generator.point(in: 0.5), center + generator.point(in: 0.5), center + generator.point(in: 0.5))
        }
    }

    @Test func triangleIntersectionFindsDistanceAndBarycentrics() throws {
        let triangle = Triangle(SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0))
        let hit = try #require(triangle.intersect(Ray(origin: SIMD3(0.25, 0.5, 2), direction: SIMD3(0, 0, -1))))
        #expect(abs(hit.distance - 2) < 1e-6)
        #expect(abs(hit.barycentric.x - 0.25) < 1e-6 && abs(hit.barycentric.y - 0.5) < 1e-6)
        #expect(triangle.intersect(Ray(origin: SIMD3(0.25, 0.5, 2), direction: SIMD3(0, 0, -1)), maximum: 1) == nil)
        #expect(triangle.intersect(Ray(origin: SIMD3(0.75, 0.75, 2), direction: SIMD3(0, 0, -1))) == nil)
        // From behind too.
        #expect(triangle.intersect(Ray(origin: SIMD3(0.25, 0.25, -1), direction: SIMD3(0, 0, 1))) != nil)
    }

    @Test func hierarchyFindsWhatEveryTriangleTestFinds() {
        let triangles = Self.soup(count: 500, seed: 7)
        let bvh = TriangleBVH(triangles: triangles)
        var generator = Generator(state: 99)
        var hits = 0
        for _ in 0..<400 {
            let origin = generator.point(in: 8)
            // Aim at the soup, so many rays hit something.
            let ray = Ray(origin: origin, direction: generator.point(in: 5) - origin)
            var nearest: (distance: Float, triangle: Int)?
            for (index, triangle) in triangles.enumerated() {
                if let hit = triangle.intersect(ray, minimum: 0.001), hit.distance < nearest?.distance ?? .infinity {
                    nearest = (hit.distance, index)
                }
            }
            let found = bvh.closestHit(ray, minimum: 0.001)
            #expect(found?.triangle == nearest?.triangle)
            if let found, let nearest { #expect(abs(found.distance - nearest.distance) < 1e-5) }
            #expect(bvh.anyHit(ray, minimum: 0.001) == (nearest != nil))
            if let nearest {
                hits += 1
                #expect(!bvh.anyHit(ray, minimum: 0.001, maximum: nearest.distance * 0.999))
            }
        }
        #expect(hits > 50, "the scene should be dense enough to test hits")
    }

    @Test func emptyHierarchyMissesEverything() {
        let bvh = TriangleBVH(triangles: [])
        #expect(bvh.closestHit(Ray(origin: .zero, direction: SIMD3(1, 0, 0))) == nil)
        #expect(!bvh.anyHit(Ray(origin: .zero, direction: SIMD3(1, 0, 0))))
        #expect(bvh.boundingBox.isEmpty)
    }

    @Test func degenerateCentroidsStillBuild() {
        // Every triangle has the same centroid, so no split can separate them.
        let triangles = (0..<20).map { i in
            let z = Float(i) * 0.01
            return Triangle(SIMD3(-1, -1, z), SIMD3(1, -1, -z), SIMD3(0, 2, 0))
        }
        let bvh = TriangleBVH(triangles: triangles)
        #expect(bvh.anyHit(Ray(origin: SIMD3(0.1, 0, 1), direction: SIMD3(0, 0, -1))))
    }
}

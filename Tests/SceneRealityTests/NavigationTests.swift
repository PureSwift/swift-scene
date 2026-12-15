import Foundation
import SceneCore
@testable import SceneReality
import Testing

/// Navigation meshes and the paths over them, which are RealityKit's own for the same surfaces.
@MainActor
@Suite struct NavigationTests {

    private typealias Mesh = NavigationMeshResource

    static let configuration = NavigationMeshResource.Configuration(cellSize: 0.1, cellHeight: 0.1, walkableSlopeAngle: 45, characterHeight: 2,
                                                                    walkableClimb: 0.3, characterRadius: 0.5)

    /// A rectangle between two corners, its far side in x as high as `rise`.
    static func floor(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float, _ y: Float = 0, rise: Float? = nil) -> [SIMD3<Float>] {
        [SIMD3(x0, y, z0), SIMD3(x0, y, z1), SIMD3(x1, rise ?? y, z1), SIMD3(x1, rise ?? y, z0)]
    }

    static func mesh(_ floors: [[SIMD3<Float>]], links: [NavigationMeshResource.OffMeshConnection] = [],
                     _ configuration: NavigationMeshResource.Configuration = configuration) throws -> NavigationMeshResource {
        let indices = floors.indices.flatMap { index in [0, 1, 2, 0, 2, 3].map { UInt32(index * 4 + $0) } }
        return try NavigationMeshResource(triangleIndices: indices, vertices: floors.flatMap(\.self), offMeshConnections: links, configuration: configuration)
    }

    static let corner = [floor(-5, -5, 5, 0), floor(0, 0, 5, 5)]
    static let islands = [floor(-5, -5, 5, -1), floor(-5, 1, 5, 5)]

    private func near(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>], _ gap: Float = 0.001) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { ($0 - $1).length < gap }
    }

    @Test("A floor with a corner is the polygons RealityKit makes of it")
    func polygons() throws {
        let mesh = try Self.mesh(Self.corner)
        #expect(mesh.polygonIndices == [[0, 1, 2, 3], [5, 6, 7], [1, 0, 4], [4, 5, 7, 8, 1], [7, 6, 9, 10]])
        #expect(near(mesh.vertices, [SIMD3(-0.7, 0.1, -0.6), SIMD3(-0.7, 0.1, -4.4), SIMD3(-4.4, 0.1, -4.4), SIMD3(-4.4, 0.1, -0.6), SIMD3(0.3, 0.1, -0.5),
                                     SIMD3(0.6, 0.1, -0.1), SIMD3(0.6, 0.1, 0.7), SIMD3(4.4, 0.1, 0.7), SIMD3(4.4, 0.1, -4.4), SIMD3(0.6, 0.1, 4.4), SIMD3(4.4, 0.1, 4.4)]))
        #expect(mesh.heightData.vertices.count == 19 && mesh.heightData.polygonTriangleIndices == [0, 4, 7, 10, 15])
        #expect(mesh.heightData.triangleIndices == [[3, 0, 2, 0, 1, 2], [2, 0, 1], [2, 0, 1], [1, 2, 0, 2, 3, 0, 3, 4, 0], [3, 0, 2, 0, 1, 2]])
        #expect(mesh.areas == Array(repeating: .init(63), count: 5) && mesh.flags == Array(repeating: [.init(15)], count: 5))
        #expect(mesh.layer == nil)

        var triangles = Self.configuration
        triangles.maximumVerticesPerPolygon = 3
        #expect(try Self.mesh(Self.corner, links: [], triangles).polygonIndices.allSatisfy { $0.count == 3 })
    }

    @Test("Paths turn where RealityKit's do, over each polygon's edge")
    func paths() throws {
        let mesh = try Self.mesh(Self.corner)
        let path = try #require(mesh.path(from: SIMD3(-4, 0, -1), to: SIMD3(1, 0, 4), filter: nil))
        // A corner's height is the polygon's it's met in, so only where they are is compared.
        #expect(near(path.map { SIMD3($0.position.x, 0, $0.position.z) }, [SIMD3(-4, 0, -1), SIMD3(-0.7, 0, -0.61628), SIMD3(0.3, 0, -0.5),
                                                                          SIMD3(0.6, 0, -0.1), SIMD3(0.67805, 0, 0.7), SIMD3(1, 0, 4)]))
        #expect(path.allSatisfy { $0.category == .meshPoint && $0.label.isEmpty })
        // As near as can be, and nothing for an end that's far from the mesh.
        let flat = try Self.mesh([Self.floor(-5, -5, 5, 5)])
        #expect(try near(#require(flat.path(from: SIMD3(-4, 0, -4), to: SIMD3(7, 0, 0), filter: nil)).map(\.position), [SIMD3(-4, 0, -4), SIMD3(4.4, 0.1, 0)]))
        #expect(flat.path(from: SIMD3(-4, 0, -4), to: SIMD3(40, 0, 4), filter: nil) == nil)
        #expect(flat.path(from: SIMD3(1, 0, 1), to: SIMD3(1, 0, 1), filter: nil)?.count == 1)
    }

    @Test("Connections join what isn't, one way or both, with their label")
    func connections() throws {
        func path(_ z: Float, _ both: Bool?, _ filter: NavigationComponent.Filter? = nil, _ change: (NavigationMeshResource) -> Void = { _ in }) throws -> [Mesh.PathNode]? {
            let link = both.map { Mesh.OffMeshConnection(startPoint: SIMD3(2, 0, -1.8), endPoint: SIMD3(2, 0, 1.8), radius: 0.5, isBidirectional: $0, label: "jump") }
            let mesh = try Self.mesh(Self.islands, links: link.map { [$0] } ?? [])
            change(mesh)
            return mesh.path(from: SIMD3(0, 0, -z), to: SIMD3(0, 0, z), filter: filter)
        }
        func end(_ path: [Mesh.PathNode]?) -> Float? { path?.last.map { ($0.position.z * 1000).rounded() / 1000 } }
        #expect(try end(path(3, nil)) == -1.6, "there's no way over")
        for z: Float in [3, -3] {
            let nodes = try #require(try path(z, true))
            #expect(nodes.map(\.category) == [.meshPoint, .offMeshConnection, .meshPoint, .meshPoint] && nodes[1].label == "jump")
            #expect(nodes.last?.position == SIMD3(0, 0, z))
        }
        #expect(try path(3, false)?.last?.position.z == 3)
        #expect(try end(path(-3, false)) == 1.6, "it's one way")

        var filter = NavigationComponent.Filter()
        filter.ignoreFlags.setFlag(.init(3))
        #expect(try path(3, true, filter)?.last?.position.z == 3)
        #expect(try end(path(3, true, filter) { $0.markFlagOnOffMeshConnections(offMeshConnectionIndices: [0], flag: .init(3)) }) == -1.6)
        var only = NavigationComponent.Filter()
        only.includeFlags.setFlag(.init(3))
        #expect(try path(3, true, only) == nil, "nothing has the flag")
    }

    @Test("A dear area is gone around")
    func costs() throws {
        let mesh = try Self.mesh([Self.floor(-5, -5, 5, -2), Self.floor(-5, 2, 5, 5), Self.floor(-5, -2, -2, 2), Self.floor(2, -2, 5, 2)])
        func side(_ filter: NavigationComponent.Filter?) -> Float? { mesh.path(from: SIMD3(-1, 0, -3.5), to: SIMD3(-1, 0, 3.5), filter: filter).map { $0[$0.count / 2].position.x } }
        #expect(try #require(side(nil)) < -2)
        mesh.markAreaInBox(boundingBox: BoundingBox(min: SIMD3(-4, -1, -0.5), max: SIMD3(-3, 1, 0.5)), area: .init(9))
        #expect(mesh.areas.filter { $0 == .init(9) }.count == 1)
        var filter = NavigationComponent.Filter()
        filter.areaCosts[.init(9)] = 50
        #expect(try #require(side(filter)) > 2)
        mesh.removeAreaInBox(boundingBox: BoundingBox(min: SIMD3(-4, -1, -0.5), max: SIMD3(-3, 1, 0.5)), area: .init(9))
        #expect(mesh.areas.contains(.init(0)) && !mesh.areas.contains(.init(9)))
        #expect(try #require(side(filter)) < -2)
    }

    @Test("Marks are of what they touch, and come off")
    func marks() throws {
        let mesh = try Self.mesh(Self.corner)
        mesh.markFlagInCylinder(position: SIMD3(-3, 0, -3), radius: 0.2, halfHeight: 1, flag: .init(2))
        #expect(mesh.flags.map(\.count) == [2, 1, 1, 1, 1] && mesh.flags[0] == [.init(2), .init(15)])
        mesh.removeFlagOnPolygons(polygonIndices: [0, 9], flag: .init(2))
        #expect(mesh.flags[0] == [.init(15)])
        mesh.markFlagInCylinder(position: SIMD3(-3, 5, -3), radius: 0.2, halfHeight: 1, flag: .init(2))
        #expect(mesh.flags[0] == [.init(15)], "it's above it")
        mesh.markAreaOnPolygons(polygonIndices: [1, 3], area: .init(7))
        #expect(mesh.areas.map(\.rawValue) == [63, 7, 63, 7, 63])
    }

    @Test("What can't be walked on throws, saying why")
    func problems() {
        func message(_ floors: [[SIMD3<Float>]], _ change: (inout Mesh.Configuration) -> Void = { _ in }) -> String {
            var configuration = Self.configuration
            change(&configuration)
            do {
                _ = try Self.mesh(floors, links: [], configuration)
                return ""
            } catch { return "\(error)" }
        }
        #expect(message([]).contains("Triangle count must be > 0"))
        #expect(message([Self.floor(-5, -5, 5, 5).reversed()]).contains("counter-clockwise"))
        #expect(message([Self.floor(-5, -5, 5, 5, 0, rise: 11.9)]).contains("walkable"), "it's steep")
        #expect(message([Self.floor(-5, -5, 5, 5, 0, rise: 5.77)]).isEmpty)
        #expect(message([Self.floor(-5, -5, 5, 5)]) { $0.cellSize = 0 }.contains("Cell size"))
        #expect(message([Self.floor(-5, -5, 5, 5)]) { $0.maximumVerticesPerPolygon = 9 }.contains("between 3 and 6"))
        #expect(throws: (any Error).self) { try NavigationMeshResource(named: "nope") }
    }

    @Test("A mesh is made of a model's, and again of what's read from another")
    func sources() async throws {
        let plane = MeshResource.generatePlane(width: 10, depth: 10)
        let made = try await NavigationMeshResource(mesh: plane, configuration: Self.configuration)
        #expect(made.polygonIndices.count == 1 && made.vertices.count == 4)
        let again = try NavigationMeshResource(polygonIndices: made.polygonIndices, vertices: made.vertices, offMeshConnections: [], configuration: made.configuration,
                                               areas: made.areas, flags: made.flags, heightData: made.heightData)
        let ends = (SIMD3<Float>(-4, 0, -4), SIMD3<Float>(4, 0, 4))
        #expect(again.path(from: ends.0, to: ends.1, filter: nil)?.map(\.position) == made.path(from: ends.0, to: ends.1, filter: nil)?.map(\.position))
        #expect(throws: (any Error).self) {
            try NavigationMeshResource(polygonIndices: [[0, 1, 9]], vertices: made.vertices, offMeshConnections: [], configuration: made.configuration,
                                       areas: [], flags: [], heightData: made.heightData)
        }
    }

    @Test("A controller finds its entity's way over the scene's mesh")
    func controller() async throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend())
        let anchor = AnchorEntity(world: .zero), ground = Entity(), walker = Entity()
        view.scene.addAnchor(anchor)
        #expect(throws: (any Error).self) { try NavigationController(entity: walker) }
        walker.components.set(NavigationComponent())
        walker.position = SIMD3(-4, 0, -4)
        anchor.addChild(ground)
        anchor.addChild(walker)
        let controller = try NavigationController(entity: walker)
        #expect(controller.pathfindStatus == .none && controller.currentPath.isEmpty)
        #expect(await controller.computePath(to: SIMD3(4, 0, 4)) == nil && controller.pathfindStatus == .failed)

        ground.components.set(NavigationMeshComponent(navigationMeshes: [try Self.mesh([Self.floor(-5, -5, 5, 5)])]))
        let path = try #require(await controller.computePath(to: SIMD3(4, 0, 4)))
        #expect(path.first?.position == SIMD3(-4, 0, -4) && controller.currentPath.count == path.count && controller.pathfindStatus == .succeeded)
        #expect(walker.position == SIMD3(-4, 0, -4), "it's the app that moves it")

        controller.requestPath(from: SIMD3(1, 0, 1), to: SIMD3(2, 0, 2))
        #expect(controller.pathfindStatus == .inProgress)
        for _ in 0..<200 where controller.pathfindStatus == .inProgress { try await Task.sleep(for: .milliseconds(5)) }
        #expect(controller.pathfindStatus == .succeeded && controller.currentPath.first?.position == SIMD3(1, 0, 1))
        controller.stopPathfind()
        #expect(controller.pathfindStatus == .none && controller.currentPath.isEmpty)
    }
}

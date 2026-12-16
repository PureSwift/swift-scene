public import Foundation
import SceneCore

/// Where a surface can be walked on, for paths to be found over, as RealityKit's `NavigationMeshResource`.
///
/// It's made as Recast makes them: polygons over what's flat enough, with the room a character needs. Paths are found where
/// the mesh itself is, whatever the transform of the entity with it, as in RealityKit.
public class NavigationMeshResource: Resource, @unchecked Sendable {

    /// A way between two places with nothing to walk on: a jump, a ladder, a door.
    public struct OffMeshConnection: Sendable {
        public var startPoint: SIMD3<Float>
        public var endPoint: SIMD3<Float>
        /// How near the mesh must be to each end.
        public var radius: Float
        public var isBidirectional: Bool
        public var label: String

        public init(startPoint: SIMD3<Float>, endPoint: SIMD3<Float>, radius: Float, isBidirectional: Bool = true, label: String = "") {
            self.startPoint = startPoint
            self.endPoint = endPoint
            self.radius = radius
            self.isBidirectional = isBidirectional
            self.label = label
        }
    }

    /// A place along a path.
    public struct PathNode: Sendable {

        public enum Category: Hashable, Sendable {
            case meshPoint
            /// The start of an off-mesh connection, with its label.
            case offMeshConnection
        }

        public var position: SIMD3<Float>
        public var category: Category
        public var label: String

        public init(position: SIMD3<Float>, category: Category = .meshPoint, label: String = "") {
            self.position = position
            self.category = category
            self.label = label
        }
    }

    /// What kind of place a polygon's in, for what it costs to cross: 63 unless it's marked.
    public struct Area: RawRepresentable, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public init(_ rawValue: UInt8) { self.rawValue = rawValue }
    }

    /// What a polygon's marked as, for whether it can be crossed. Each has 15.
    public struct Flag: RawRepresentable, Hashable, Sendable {
        public let rawValue: UInt16
        public init(rawValue: UInt16) { self.rawValue = rawValue }
        public init(_ rawValue: UInt16) { self.rawValue = rawValue }
    }

    /// Flags below 64, each a bit.
    public struct FlagGroup: OptionSet, Hashable, Sendable {
        public var rawValue: UInt64
        public init(rawValue: UInt64) { self.rawValue = rawValue }
        public init(_ rawValue: UInt64) { self.rawValue = rawValue }
        public mutating func setFlag(_ flag: Flag) { rawValue |= 1 << UInt64(flag.rawValue) }
        public mutating func unsetFlag(_ flag: Flag) { rawValue &= ~(1 << UInt64(flag.rawValue)) }
    }

    public struct Layer: RawRepresentable, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public init(_ rawValue: UInt32) { self.rawValue = rawValue }
    }

    /// Who's to walk, and how finely to look.
    public struct Configuration: Sendable {

        public enum PartitionMethod: Hashable, Sendable {
            case watershed
            case monotone
            case layer
        }

        public var cellSize: Double
        public var cellHeight: Double
        /// In degrees.
        public var walkableSlopeAngle: Double
        public var characterHeight: Double
        public var walkableClimb: Double
        public var characterRadius: Double
        public var maximumEdgeLength = 10.0
        public var maximumSimplificationError = 0.1
        public var minimumCellsPerRegion = 0
        public var minimumCellsToMergeRegions = 0
        public var detailSampleDistance = 1.0
        public var detailSampleMaximumError = 10.0
        public var maximumVerticesPerPolygon = 6
        public var partitionMethod = PartitionMethod.watershed

        public init(cellSize: Double, cellHeight: Double, walkableSlopeAngle: Double, characterHeight: Double, walkableClimb: Double,
                    characterRadius: Double) {
            self.cellSize = cellSize
            self.cellHeight = cellHeight
            self.walkableSlopeAngle = walkableSlopeAngle
            self.characterHeight = characterHeight
            self.walkableClimb = walkableClimb
            self.characterRadius = characterRadius
        }

        var settings: NavigationMeshSettings {
            var settings = NavigationMeshSettings(cellSize: Float(cellSize), cellHeight: Float(cellHeight), walkableSlope: Float(walkableSlopeAngle) * .pi / 180,
                                                  height: Float(characterHeight), climb: Float(walkableClimb), radius: Float(characterRadius))
            settings.maximumEdgeLength = Float(maximumEdgeLength)
            settings.maximumSimplificationError = Float(maximumSimplificationError)
            settings.minimumRegionCells = minimumCellsPerRegion
            settings.mergedRegionCells = minimumCellsToMergeRegions
            settings.detailSampleDistance = Float(detailSampleDistance)
            settings.detailMaximumError = Float(detailSampleMaximumError)
            settings.maximumVertices = maximumVerticesPerPolygon
            settings.partition = switch partitionMethod {
            case .watershed: .watershed
            case .monotone: .monotone
            case .layer: .layers
            }
            return settings
        }
    }

    /// Finer triangles over the polygons, as high as the surface is.
    public struct HeightData: Sendable {
        public var vertices: [SIMD3<Float>]
        /// Each polygon's, three indices a triangle from its own first vertex.
        public var triangleIndices: [[Int]]
        /// Each polygon's first vertex.
        public var polygonTriangleIndices: [Int]

        public init(vertices: [SIMD3<Float>], triangleIndices: [[Int]], polygonTriangleIndices: [Int]) {
            self.vertices = vertices
            self.triangleIndices = triangleIndices
            self.polygonTriangleIndices = polygonTriangleIndices
        }
    }

    public let polygonIndices: [[Int]]
    public let vertices: [SIMD3<Float>]
    public let offMeshConnections: [OffMeshConnection]
    public let configuration: Configuration
    public let heightData: HeightData
    /// The layer it's on, none unless it's set: characters that move on a layer use the mesh on it.
    public var layer: Layer?

    private let graph: NavigationGraph
    private let lock = NSLock()
    private var storedAreas: [UInt8]
    private var storedFlags: [Set<UInt16>]

    /// What each polygon's area is, and then each connection's, 0 unless it's marked.
    public var areas: [Area] { lock.withLock { storedAreas.map(Area.init(rawValue:)) } }

    /// Each polygon's flags, and then each connection's, least first.
    public var flags: [[Flag]] { lock.withLock { storedFlags.map { $0.sorted().map(Flag.init(rawValue:)) } } }

    private init(_ data: NavigationMeshData, _ connections: [OffMeshConnection], _ configuration: Configuration, areas: [UInt8], flags: [Set<UInt16>]) {
        polygonIndices = data.polygons
        vertices = data.vertices
        offMeshConnections = connections
        self.configuration = configuration
        heightData = HeightData(vertices: data.detailVertices, triangleIndices: data.detailTriangles, polygonTriangleIndices: data.detailStarts)
        graph = NavigationGraph(data, links: connections.map {
            NavigationLink(start: $0.startPoint, end: $0.endPoint, radius: $0.radius, isBidirectional: $0.isBidirectional)
        }, cellHeight: Float(configuration.cellHeight), climb: Float(configuration.walkableClimb))
        let count = data.polygons.count + connections.count
        storedAreas = (0..<count).map { $0 < areas.count ? areas[$0] : 0 }
        storedFlags = (0..<count).map { $0 < flags.count ? flags[$0] : [15] }
    }

    // MARK: Making one

    private static func missing(_ name: String) -> RealityKitError { .resourceNotFound("NavigationMeshResource named '\(name)'") }

    /// Throws: they're kept in Reality Composer Pro's files, whose format isn't published.
    public convenience init(named name: String, in bundle: Bundle? = nil) throws { throw Self.missing(name) }

    public convenience init(named name: String, in bundle: Bundle? = nil) async throws { throw Self.missing(name) }

    /// Makes one over triangles wound counter-clockwise from above.
    public convenience init(triangleIndices: [UInt32], vertices: [SIMD3<Float>], offMeshConnections: [OffMeshConnection] = [],
                            configuration: Configuration) throws {
        let data: NavigationMeshData
        do {
            data = try NavigationMeshData(indices: triangleIndices, vertices: vertices, settings: configuration.settings)
        } catch {
            let problem = switch error {
            case .badSettings(let problem): problem
            case .noTriangles: "Triangle count must be > 0"
            case .indicesOutOfBounds: "Triangle indices are out of bounds for vertex data"
            case .nothingWalkable: "Could not find any walkable triangles. Check walkableSlopeAngle and ensure that triangles are wound counter-clockwise."
            case .regionsTooSmall: "Region filtering produced no walkable polygons. Reduce minimumCellsPerRegion or ensure the walkable area is large enough for the given cellSize."
            case .nothingLeft: "No polygons could be made of the walkable area"
            }
            throw RealityKitError.invalidMesh(problem)
        }
        self.init(data, offMeshConnections, configuration, areas: data.polygons.map { _ in 63 }, flags: [])
    }

    public convenience init(triangleIndices: [UInt32], vertices: [SIMD3<Float>], offMeshConnections: [OffMeshConnection] = [],
                            configuration: Configuration) async throws {
        try self.init(triangleIndices, vertices, offMeshConnections, configuration)
    }

    /// The same, where there's an `async` one that Swift would choose.
    private convenience init(_ indices: [UInt32], _ vertices: [SIMD3<Float>], _ connections: [OffMeshConnection], _ configuration: Configuration) throws {
        try self.init(triangleIndices: indices, vertices: vertices, offMeshConnections: connections, configuration: configuration)
    }

    private convenience init(_ mesh: MeshResource, _ connections: [OffMeshConnection], _ configuration: Configuration) throws {
        let buffer = mesh.mesh
        var indices: [UInt32] = []
        for submesh in buffer.submeshes where submesh.primitive == .triangles {
            indices += submesh.range.map { UInt32(buffer.indices?[$0] ?? $0) }
        }
        try self.init(triangleIndices: indices, vertices: buffer.positions, offMeshConnections: connections, configuration: configuration)
    }

    public convenience init(mesh: MeshResource, offMeshConnections: [OffMeshConnection] = [], configuration: Configuration) throws {
        try self.init(mesh, offMeshConnections, configuration)
    }

    public convenience init(mesh: MeshResource, offMeshConnections: [OffMeshConnection] = [], configuration: Configuration) async throws {
        try self.init(mesh, offMeshConnections, configuration)
    }

    public convenience init(meshDescriptor: MeshDescriptor, offMeshConnections: [OffMeshConnection] = [], configuration: Configuration) throws {
        try self.init(MeshResource.generate(from: [meshDescriptor]), offMeshConnections, configuration)
    }

    public convenience init(meshDescriptor: MeshDescriptor, offMeshConnections: [OffMeshConnection] = [], configuration: Configuration) async throws {
        let mesh: MeshResource = try await MeshResource(from: [meshDescriptor])
        try self.init(mesh, offMeshConnections, configuration)
    }

    /// One as it was read from another: `polygonIndices`, `vertices` and the rest of it.
    public convenience init(polygonIndices: [[Int]], vertices: [SIMD3<Float>], offMeshConnections: [OffMeshConnection], configuration: Configuration,
                            areas: [Area], flags: [[Flag]], heightData: HeightData) throws {
        let polygons = polygonIndices.allSatisfy { $0.count >= 3 && $0.allSatisfy(vertices.indices.contains) }
        let heights = zip(heightData.triangleIndices, heightData.polygonTriangleIndices).allSatisfy { triangles, start in
            start >= 0 && triangles.allSatisfy { $0 >= 0 && $0 + start < heightData.vertices.count }
        }
        guard polygons, heights else { throw RealityKitError.invalidMesh("Polygon indices are out of bounds for vertex data") }
        var data = NavigationMeshData()
        data.vertices = vertices
        data.polygons = polygonIndices
        data.detailVertices = heightData.vertices
        let detailed = min(heightData.triangleIndices.count, heightData.polygonTriangleIndices.count)
        data.detailTriangles = Array(heightData.triangleIndices.prefix(detailed))
        data.detailStarts = Array(heightData.polygonTriangleIndices.prefix(detailed))
        self.init(data, offMeshConnections, configuration, areas: areas.isEmpty ? polygonIndices.map { _ in 63 } : areas.map(\.rawValue),
                  flags: flags.map { Set($0.map(\.rawValue)) })
    }

    // MARK: Marking it

    private func change(_ polygons: [Int], _ change: (Int) -> Void) {
        lock.withLock { for polygon in polygons where storedAreas.indices.contains(polygon) { change(polygon) } }
    }

    private func mark(_ polygons: [Int], _ area: Area) { change(polygons) { storedAreas[$0] = area.rawValue } }
    private func unmark(_ polygons: [Int], _ area: Area) { change(polygons) { if storedAreas[$0] == area.rawValue { storedAreas[$0] = 0 } } }
    private func mark(_ polygons: [Int], _ flag: Flag) { change(polygons) { storedFlags[$0].insert(flag.rawValue) } }
    private func unmark(_ polygons: [Int], _ flag: Flag) { change(polygons) { storedFlags[$0].remove(flag.rawValue) } }

    /// The polygons with a part between two heights that isn't wholly to one side of an outline, seen from above.
    private func polygons(_ low: Float, _ high: Float, _ touches: ([SIMD2<Float>]) -> Bool) -> [Int] {
        polygonIndices.indices.filter { index in
            let corners = polygonIndices[index].map { vertices[$0] }
            guard let lowest = corners.map(\.y).min(), let highest = corners.map(\.y).max(), lowest <= high, highest >= low else { return false }
            return touches(corners.map { SIMD2($0.x, $0.z) })
        }
    }

    private func polygons(inCylinder center: SIMD3<Float>, _ radius: Float, _ halfHeight: Float) -> [Int] {
        polygons(center.y - halfHeight, center.y + halfHeight) { corners in
            let point = SIMD2(center.x, center.z)
            var isInside = true, sign: Float = 0
            for at in corners.indices {
                let a = corners[at], way = corners[(at + 1) % corners.count] - a, off = point - a
                let turn = way.x * off.y - way.y * off.x
                if turn * sign < 0 { isInside = false }
                if turn != 0 { sign = turn }
                let t = min(max((off * way).sum() / max((way * way).sum(), 1e-12), 0), 1), gap = off - way * t
                if (gap * gap).sum() <= radius * radius { return true }
            }
            return isInside
        }
    }

    private func polygons(in box: BoundingBox) -> [Int] {
        polygons(box.min.y, box.max.y) { corners in
            let low = SIMD2(box.min.x, box.min.z), high = SIMD2(box.max.x, box.max.z)
            let sides = [low, SIMD2(high.x, low.y), high, SIMD2(low.x, high.y)]
            // Apart if a line across any side of either has one all to one side of the other.
            let axes = [SIMD2<Float>(1, 0), SIMD2(0, 1)] + corners.indices.map { at in
                let way = corners[(at + 1) % corners.count] - corners[at]
                return SIMD2(-way.y, way.x)
            }
            return axes.allSatisfy { axis in
                let a = corners.map { ($0 * axis).sum() }, b = sides.map { ($0 * axis).sum() }
                return a.min()! <= b.max()! && b.min()! <= a.max()!
            }
        }
    }

    public func markAreaInCylinder(position: SIMD3<Float>, radius: Float, halfHeight: Float, area: Area) {
        mark(polygons(inCylinder: position, radius, halfHeight), area)
    }
    public func markFlagInCylinder(position: SIMD3<Float>, radius: Float, halfHeight: Float, flag: Flag) {
        mark(polygons(inCylinder: position, radius, halfHeight), flag)
    }
    public func markAreaInBox(boundingBox: BoundingBox, area: Area) { mark(polygons(in: boundingBox), area) }
    public func markFlagInBox(boundingBox: BoundingBox, flag: Flag) { mark(polygons(in: boundingBox), flag) }

    public func removeAreaInCylinder(position: SIMD3<Float>, radius: Float, halfHeight: Float, area: Area) {
        unmark(polygons(inCylinder: position, radius, halfHeight), area)
    }
    public func removeFlagInCylinder(position: SIMD3<Float>, radius: Float, halfHeight: Float, flag: Flag) {
        unmark(polygons(inCylinder: position, radius, halfHeight), flag)
    }
    public func removeAreaInBox(boundingBox: BoundingBox, area: Area) { unmark(polygons(in: boundingBox), area) }
    public func removeFlagInBox(boundingBox: BoundingBox, flag: Flag) { unmark(polygons(in: boundingBox), flag) }

    private func onlyPolygons(_ indices: [Int]) -> [Int] { indices.filter(polygonIndices.indices.contains) }
    private func connections(_ indices: [Int]) -> [Int] { indices.filter(offMeshConnections.indices.contains).map { $0 + polygonIndices.count } }

    public func markAreaOnPolygons(polygonIndices: [Int], area: Area) { mark(onlyPolygons(polygonIndices), area) }
    public func markFlagOnPolygons(polygonIndices: [Int], flag: Flag) { mark(onlyPolygons(polygonIndices), flag) }
    public func removeAreaOnPolygons(polygonIndices: [Int], area: Area) { unmark(onlyPolygons(polygonIndices), area) }
    public func removeFlagOnPolygons(polygonIndices: [Int], flag: Flag) { unmark(onlyPolygons(polygonIndices), flag) }

    public func markAreaOnOffMeshConnections(offMeshConnectionIndices: [Int], area: Area) { mark(connections(offMeshConnectionIndices), area) }
    public func markFlagOnOffMeshConnections(offMeshConnectionIndices: [Int], flag: Flag) { mark(connections(offMeshConnectionIndices), flag) }
    public func removeAreaOnOffMeshConnections(offMeshConnectionIndices: [Int], area: Area) { unmark(connections(offMeshConnectionIndices), area) }
    public func removeFlagOnOffMeshConnections(offMeshConnectionIndices: [Int], flag: Flag) { unmark(connections(offMeshConnectionIndices), flag) }

    // MARK: Paths

    func path(from start: SIMD3<Float>, to end: SIMD3<Float>, filter: NavigationComponent.Filter?) -> [PathNode]? {
        let (areas, flags) = lock.withLock { (storedAreas, storedFlags) }
        var allowed = NavigationFilter()
        if let filter {
            allowed.included = filter.includeFlags.rawValue
            allowed.excluded = filter.ignoreFlags.rawValue
            allowed.costs = Dictionary(uniqueKeysWithValues: filter.areaCosts.map { ($0.key.rawValue, $0.value) })
        }
        let masks = flags.map { $0.reduce(into: UInt64(0)) { $0 |= 1 << UInt64($1) } }
        return graph.path(from: start, to: end, areas: areas, flags: masks, filter: allowed)?.map { step in
            PathNode(position: step.position, category: step.link == nil ? .meshPoint : .offMeshConnection, label: step.link.map { offMeshConnections[$0].label } ?? "")
        }
    }
}

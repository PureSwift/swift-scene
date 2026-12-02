import SceneCore

/// A voxel's grid coordinates and its shell (`MDLVoxelIndex`): 0 for a voxel the surface passes through, negative
/// inside the surface and positive outside it.
public typealias VoxelIndex = SIMD4<Int32>

/// The least and greatest of each component of a set of voxel indices (`MDLVoxelIndexExtent`).
public struct VoxelIndexExtent: Hashable, Sendable {
    public var minimumExtent: VoxelIndex
    public var maximumExtent: VoxelIndex

    public init(minimumExtent: VoxelIndex, maximumExtent: VoxelIndex) {
        self.minimumExtent = minimumExtent
        self.maximumExtent = maximumExtent
    }

    /// The extent of no voxels, as Model I/O gives it.
    public static let empty = VoxelIndexExtent(minimumExtent: VoxelIndex(repeating: .max),
                                               maximumExtent: VoxelIndex(repeating: -.max))
}

/// A sparse grid of voxels (`MDLVoxelArray`): those a mesh's surface passes through, and optionally shells of them
/// inside and outside it.
///
/// The grid follows Model I/O, as recorded (`Tests/SceneModelTests/Fixtures/oracle/model-voxels.json`):
/// - voxels are cubes whose side is the voxelized bounds' height (their y extent) over the divisions;
/// - the grid is centered on the origin, `2N` voxels a side for the least power of two `N` with `N` voxels reaching
///   from the origin to twice the farthest bound, and starts a hundredth of a voxel inside its corner;
/// - voxel `i` spans `[origin + i·side, origin + (i + 1)·side]`, and the array's bounding box runs from its least
///   index plus one to its greatest plus one, in sides from the origin;
/// - a voxel lies on the surface when a triangle crosses it; the voxels around the surface form shells one voxel
///   thick, counted as rings of neighbors (faces, edges and corners), within the grid;
/// - set operations match voxels by position, whatever their shells, and leave every result in shell 0.
///
/// Where this departs from Model I/O: its outer shells round off at a box's edges and corners, where these are square;
/// its `mesh()` of a signed shell field is its own surface, where this extracts one by marching tetrahedra through the
/// voxels' centers; and its meshes of arrays made from index data are scaled in ways this doesn't follow.
open class VoxelArray: ModelObject {
    /// The grid's corner, the same on each axis.
    public private(set) var gridOrigin: Float
    /// A voxel's side.
    public private(set) var voxelExtent: Float
    /// Each voxel's shell, by position.
    private var voxels: [SIMD3<Int32>: Int32] = [:] {
        didSet { if !voxels.isEmpty { unfilledBounds = nil } }
    }
    /// The bounding box of an array made with no voxels that hasn't had any since, as Model I/O gives it; nil once
    /// it has.
    private var unfilledBounds: BoundingBox?

    /// Whether the array holds a signed shell field (`isValidSignedShellField`): it was made with shells or
    /// converted.
    public private(set) var isValidSignedShellField = false
    /// `shellFieldInteriorThickness`, which Model I/O leaves 0.
    public var shellFieldInteriorThickness: Float = 0
    /// `shellFieldExteriorThickness`, which Model I/O leaves 0.
    public var shellFieldExteriorThickness: Float = 0

    // MARK: Making

    /// The voxels the surfaces of `asset`'s meshes pass through, `divisions` voxels to its height
    /// (`initWithAsset:divisions:patchRadius:`). The patch radius has no effect.
    public convenience init(asset: ModelAsset, divisions: Int32, patchRadius: Float) {
        self.init(asset: asset, divisions: divisions, interiorShells: 0, exteriorShells: 0, patchRadius: patchRadius)
        isValidSignedShellField = false
    }

    /// The same, with `interiorShells` shells inside the surface and `exteriorShells` outside
    /// (`initWithAsset:divisions:interiorShells:exteriorShells:patchRadius:`).
    public init(asset: ModelAsset, divisions: Int32, interiorShells: Int32, exteriorShells: Int32, patchRadius: Float) {
        let triangles = asset.objects.flatMap(Self.worldTriangles(of:))
        let grid = Self.grid(bounds: asset.boundingBox, divisions: divisions)
        gridOrigin = grid.origin
        voxelExtent = grid.side
        super.init()
        voxels = Self.voxelize(triangles, grid: grid, interiorShells: Int(max(interiorShells, 0)),
                               exteriorShells: Int(max(exteriorShells, 0)))
        if voxels.isEmpty { unfilledBounds = BoundingBox(min: .zero, max: SIMD3(repeating: -1)) }
        isValidSignedShellField = true
    }

    /// The same, with shells reaching `interiorWidth` inside the surface and `exteriorWidth` outside: at least one
    /// each, and one less than the voxels the width spans
    /// (`initWithAsset:divisions:interiorNBWidth:exteriorNBWidth:patchRadius:`).
    public convenience init(asset: ModelAsset, divisions: Int32, interiorNBWidth interiorWidth: Float,
                            exteriorNBWidth exteriorWidth: Float, patchRadius: Float) {
        let side = Self.grid(bounds: asset.boundingBox, divisions: divisions).side
        self.init(asset: asset, divisions: divisions, interiorShells: Self.shells(spanning: interiorWidth, side: side),
                  exteriorShells: Self.shells(spanning: exteriorWidth, side: side), patchRadius: patchRadius)
    }

    /// An array of `indices` on a grid of `voxelExtent` voxels starting at the origin
    /// (`initWithData:boundingBox:voxelExtent:`). Model I/O places the voxels without the bounding box, and so does
    /// this; it's the array's bounding box only while the array has had no voxels.
    public init(indices: [VoxelIndex], boundingBox: BoundingBox, voxelExtent: Float) {
        gridOrigin = 0
        self.voxelExtent = voxelExtent
        super.init()
        for index in indices { setVoxel(atIndex: index) }
        if voxels.isEmpty { unfilledBounds = boundingBox }
    }

    static func shells(spanning width: Float, side: Float) -> Int32 {
        guard side > 0 else { return 1 }
        return max(1, Int32((width / side).rounded(.up)) - 1)
    }

    struct Grid {
        var origin: Float
        var side: Float
        /// Voxels a side.
        var count: Int32
    }

    /// Model I/O's grid for `bounds` at `divisions`.
    static func grid(bounds: BoundingBox, divisions: Int32) -> Grid {
        let divisions = Float(max(divisions, 1))
        var side = bounds.isEmpty ? 1 : (bounds.max.y - bounds.min.y) / divisions
        if !(side > 0) { side = bounds.isEmpty ? 1 : max(bounds.extents.max() / divisions, 1e-6) }
        let reach = bounds.isEmpty ? 0 : max(pointwiseMax(magnitude(bounds.min), magnitude(bounds.max)).max(), 0)
        var half: Int32 = 1
        while Float(half) < 2 * reach / side, half < 1 << 20 { half *= 2 }
        return Grid(origin: -Float(half) * side + side / 100, side: side, count: 2 * half)
    }

    static func worldTriangles(of object: ModelObject) -> [Triangle] {
        var triangles = (object as? ModelMesh)?.worldTriangles().map(\.triangle) ?? []
        for child in object.childList { triangles += worldTriangles(of: child) }
        return triangles
    }

    /// The voxels `triangles` cross, and the shells around them.
    static func voxelize(_ triangles: [Triangle], grid: Grid, interiorShells: Int, exteriorShells: Int) -> [SIMD3<Int32>: Int32] {
        var result: [SIMD3<Int32>: Int32] = [:]
        let last = grid.count - 1
        func cell(_ value: Float) -> Int32 {
            Int32(max(min(((value - grid.origin) / grid.side).rounded(.down), Float(last)), 0))
        }
        let half = SIMD3<Float>(repeating: grid.side / 2)
        for triangle in triangles {
            let box = triangle.boundingBox
            for z in cell(box.min.z)...cell(box.max.z) {
                for y in cell(box.min.y)...cell(box.max.y) {
                    for x in cell(box.min.x)...cell(box.max.x) {
                        let index = SIMD3(x, y, z)
                        guard result[index] == nil else { continue }
                        let center = SIMD3<Float>(grid.origin, grid.origin, grid.origin)
                            + (SIMD3<Float>(Float(x), Float(y), Float(z)) + 0.5) * grid.side
                        if triangle.overlaps(center: center, halfExtent: half) { result[index] = 0 }
                    }
                }
            }
        }
        let rings = max(interiorShells, exteriorShells)
        guard rings > 0, !result.isEmpty else { return result }
        let bvh = TriangleBVH(triangles: triangles)
        var front = Array(result.keys)
        for ring in 1...rings {
            var next: [SIMD3<Int32>] = []
            for voxel in front {
                for dz in Int32(-1)...1 {
                    for dy in Int32(-1)...1 {
                        for dx in Int32(-1)...1 {
                            let neighbor = voxel &+ SIMD3(dx, dy, dz)
                            guard result[neighbor] == nil, neighbor.min() >= 0, neighbor.max() <= last else { continue }
                            let center = SIMD3<Float>(repeating: grid.origin)
                                + (SIMD3<Float>(Float(neighbor.x), Float(neighbor.y), Float(neighbor.z)) + 0.5) * grid.side
                            let inside = bvh.contains(center)
                            // Claimed either way, so the next ring grows from it.
                            result[neighbor] = inside ? Int32(-ring) : Int32(ring)
                            next.append(neighbor)
                        }
                    }
                }
            }
            front = next
        }
        return result.filter { $0.value == 0 || ($0.value < 0 ? -Int($0.value) <= interiorShells : Int($0.value) <= exteriorShells) }
    }

    // MARK: Voxels

    /// How many voxels the array holds.
    public var count: Int { voxels.count }

    /// Every voxel's index (`voxelIndices`), ordered by z, then y, then x.
    public func voxelIndices() -> [VoxelIndex] {
        voxels.keys.sorted { ($0.z, $0.y, $0.x) < ($1.z, $1.y, $1.x) }.map { VoxelIndex($0.x, $0.y, $0.z, voxels[$0]!) }
    }

    /// The voxels whose indices lie within `extent`, bounds included (`voxelsWithinExtent:`).
    public func voxels(within extent: VoxelIndexExtent) -> [VoxelIndex] {
        voxelIndices().filter { all($0 .>= extent.minimumExtent .& $0 .<= extent.maximumExtent) }
    }

    /// Whether the array holds `index`, any value matching the components allowed to be any
    /// (`voxelExistsAtIndex:allowAnyX:allowAnyY:allowAnyZ:allowAnyShell:`). As in Model I/O, a voxel at the
    /// position given counts whatever its shell; the shell only has to match when a coordinate may be any.
    public func voxelExists(atIndex index: VoxelIndex, allowAnyX: Bool = false, allowAnyY: Bool = false,
                            allowAnyZ: Bool = false, allowAnyShell: Bool = false) -> Bool {
        if !allowAnyX, !allowAnyY, !allowAnyZ { return voxels[SIMD3(index.x, index.y, index.z)] != nil }
        return voxels.contains { position, shell in
            (allowAnyX || position.x == index.x) && (allowAnyY || position.y == index.y)
                && (allowAnyZ || position.z == index.z) && (allowAnyShell || shell == index.w)
        }
    }

    /// Adds the voxel `index` (`setVoxelAtIndex:`). As in Model I/O, a voxel already at its position keeps its shell.
    public func setVoxel(atIndex index: VoxelIndex) {
        let position = SIMD3(index.x, index.y, index.z)
        if voxels[position] == nil { voxels[position] = index.w }
    }

    /// Adds the voxels `mesh`'s surface passes through, on a grid made for it as for an asset
    /// (`setVoxelsForMesh:divisions:patchRadius:`).
    public func setVoxels(for mesh: ModelMesh, divisions: Int32, patchRadius: Float) {
        setVoxels(for: mesh, divisions: divisions, interiorShells: 0, exteriorShells: 0, patchRadius: patchRadius)
    }

    /// The same, with shells (`setVoxelsForMesh:divisions:interiorShells:exteriorShells:patchRadius:`).
    public func setVoxels(for mesh: ModelMesh, divisions: Int32, interiorShells: Int32, exteriorShells: Int32,
                          patchRadius: Float) {
        let triangles = Self.worldTriangles(of: mesh)
        var bounds = BoundingBox.empty
        for triangle in triangles { bounds = bounds.union(triangle.boundingBox) }
        let added = Self.voxelize(triangles, grid: Self.grid(bounds: bounds, divisions: divisions),
                                  interiorShells: Int(max(interiorShells, 0)), exteriorShells: Int(max(exteriorShells, 0)))
        voxels.merge(added) { _, new in new }
    }

    /// The same, with shells reaching the widths given
    /// (`setVoxelsForMesh:divisions:interiorNBWidth:exteriorNBWidth:patchRadius:`).
    public func setVoxels(for mesh: ModelMesh, divisions: Int32, interiorNBWidth interiorWidth: Float,
                          exteriorNBWidth exteriorWidth: Float, patchRadius: Float) {
        var bounds = BoundingBox.empty
        for triangle in Self.worldTriangles(of: mesh) { bounds = bounds.union(triangle.boundingBox) }
        let side = Self.grid(bounds: bounds, divisions: divisions).side
        setVoxels(for: mesh, divisions: divisions, interiorShells: Self.shells(spanning: interiorWidth, side: side),
                  exteriorShells: Self.shells(spanning: exteriorWidth, side: side), patchRadius: patchRadius)
    }

    // MARK: Set operations

    /// Adds `other`'s voxels, by their indices whatever grid they're on (`unionWithVoxels:`). Every voxel ends in
    /// shell 0, and the array no longer holds a signed shell field.
    public func union(with other: VoxelArray) {
        voxels = voxels.merging(other.voxels) { _, _ in 0 }.mapValues { _ in 0 }
        isValidSignedShellField = false
    }

    /// Keeps only the voxels `other` also has (`intersectWithVoxels:`), as `union(with:)` leaves them.
    public func intersect(with other: VoxelArray) {
        voxels = voxels.filter { other.voxels[$0.key] != nil }.mapValues { _ in 0 }
        isValidSignedShellField = false
    }

    /// Removes the voxels `other` has (`differenceWithVoxels:`), as `union(with:)` leaves the rest.
    public func difference(with other: VoxelArray) {
        voxels = voxels.filter { other.voxels[$0.key] == nil }.mapValues { _ in 0 }
        isValidSignedShellField = false
    }

    // MARK: Space

    /// The least and greatest index components (`voxelIndexExtent`). With no voxels, Model I/O's extent of none,
    /// or for an array that has never had any, from 0 to -1 in each coordinate and 0 in the shell.
    public var voxelIndexExtent: VoxelIndexExtent {
        guard !voxels.isEmpty else {
            guard unfilledBounds != nil else { return .empty }
            return VoxelIndexExtent(minimumExtent: .zero, maximumExtent: VoxelIndex(-1, -1, -1, 0))
        }
        var low = VoxelIndex(repeating: .max), high = VoxelIndex(repeating: .min)
        for (position, shell) in voxels {
            let index = VoxelIndex(position.x, position.y, position.z, shell)
            low = pointwiseMin(low, index)
            high = pointwiseMax(high, index)
        }
        return VoxelIndexExtent(minimumExtent: low, maximumExtent: high)
    }

    /// The array's bounding box, as Model I/O works it out: from the least index plus one to the greatest plus
    /// one, in voxel sides from the grid's corner (`boundingBox`). Emptied arrays give an inverted box of the largest
    /// floats; one never given voxels, the box it was made with from index data, or from 0 to -1 from an asset.
    public var voxelBoundingBox: BoundingBox {
        guard !voxels.isEmpty else {
            return unfilledBounds
                ?? BoundingBox(min: SIMD3(repeating: .greatestFiniteMagnitude), max: SIMD3(repeating: -.greatestFiniteMagnitude))
        }
        let extent = voxelIndexExtent
        return BoundingBox(min: corner(of: SIMD3(extent.minimumExtent.x, extent.minimumExtent.y, extent.minimumExtent.z) &+ 1),
                           max: corner(of: SIMD3(extent.maximumExtent.x, extent.maximumExtent.y, extent.maximumExtent.z) &+ 1))
    }

    func corner(of position: SIMD3<Int32>) -> SIMD3<Float> {
        SIMD3(repeating: gridOrigin) + SIMD3<Float>(Float(position.x), Float(position.y), Float(position.z)) * voxelExtent
    }

    /// The center of the voxel at `index` (`spatialLocationOfIndex:`).
    public func spatialLocation(ofIndex index: VoxelIndex) -> SIMD3<Float> {
        corner(of: SIMD3(index.x, index.y, index.z)) + voxelExtent / 2
    }

    /// The voxel `location` falls in, in shell 0 (`indexOfSpatialLocation:`). As Model I/O does, this rounds down
    /// by truncating and subtracting one at or below zero, so a location exactly on a boundary at or below the
    /// grid's corner falls a voxel lower.
    public func index(ofSpatialLocation location: SIMD3<Float>) -> VoxelIndex {
        func component(_ value: Float) -> Int32 {
            let scaled = (value - gridOrigin) / voxelExtent
            guard scaled.isFinite else { return 0 }
            let clamped = max(min(scaled, Float(Int32.max / 2)), Float(Int32.min / 2))
            return clamped <= 0 ? Int32(clamped) - 1 : Int32(clamped)
        }
        return VoxelIndex(component(location.x), component(location.y), component(location.z), 0)
    }

    /// The bounds of the voxel at `index` (`voxelBoundingBoxAtIndex:`).
    public func voxelBoundingBox(atIndex index: VoxelIndex) -> BoundingBox {
        let low = corner(of: SIMD3(index.x, index.y, index.z))
        return BoundingBox(min: low, max: low + voxelExtent)
    }

    // MARK: Signed shell field

    /// Makes every shell its distance from the surface, inside or out (`convertToSignedShellField`).
    public func convertToSignedShellField() {
        voxels = voxels.mapValues { abs($0) }
        isValidSignedShellField = true
    }

    // MARK: Meshes

    /// A mesh of the array (`meshUsingAllocator:`), one triangle list whose indices count up.
    ///
    /// Of a signed shell field, a surface around the solid the voxels enclose, in space, with positions and normals
    /// interleaved in one buffer and an `Octree material`, as Model I/O lays it out. Otherwise each face of a voxel
    /// that no other voxel covers, as two triangles, in voxel units from the least index, with positions and normals
    /// in buffers of their own and a `Voxels-Material`. Model I/O smooths the faces' corners and normals; these are
    /// the faces as they are.
    public func mesh(allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh? {
        let field = isValidSignedShellField && !voxels.isEmpty
        let triangles = voxels.isEmpty ? [] : field ? surfaceTriangles() : faceTriangles()
        return Self.mesh(triangles, interleaved: field, allocator: allocator)
    }

    /// A box for each voxel, in space (`coarseMesh`, `coarseMeshUsingAllocator:`): 4 corners and 2 triangles for
    /// each face, laid out as a signed shell field's `mesh()`.
    public func coarseMesh(allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh? {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt32] = []
        positions.reserveCapacity(voxels.count * 24)
        let faces: [(normal: SIMD3<Float>, corners: [SIMD3<Float>], triangles: [UInt32])] = [
            (SIMD3(0, 0, -1), [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0)], [0, 2, 1, 1, 2, 3]),
            (SIMD3(-1, 0, 0), [SIMD3(0, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 1)], [0, 2, 1, 1, 2, 3]),
            (SIMD3(0, 0, 1), [SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(0, 1, 1), SIMD3(1, 1, 1)], [0, 1, 2, 1, 3, 2]),
            (SIMD3(1, 0, 0), [SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(1, 0, 1), SIMD3(1, 1, 1)], [0, 3, 2, 0, 1, 3]),
            (SIMD3(0, -1, 0), [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 1)], [0, 1, 3, 0, 3, 2]),
            (SIMD3(0, 1, 0), [SIMD3(0, 1, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 1), SIMD3(1, 1, 1)], [0, 2, 1, 1, 2, 3]),
        ]
        for index in voxelIndices() {
            let low = corner(of: SIMD3(index.x, index.y, index.z))
            for face in faces {
                let base = UInt32(positions.count)
                for c in face.corners {
                    positions.append(low + c * voxelExtent)
                    normals.append(face.normal)
                }
                indices += face.triangles.map { base + $0 }
            }
        }
        return Self.mesh(positions: positions, normals: normals, indices: indices, interleaved: true, allocator: allocator)
    }

    /// Each uncovered voxel face, in the order and corners Model I/O gives them.
    func faceTriangles() -> [(Triangle, SIMD3<Float>)] {
        let extent = voxelIndexExtent
        let least = SIMD3(extent.minimumExtent.x, extent.minimumExtent.y, extent.minimumExtent.z)
        // Corners as (x, y, z) of 0 (low) or 1 (high), for −z, −y, −x, +x, +y, +z.
        let faces: [(SIMD3<Int32>, SIMD3<Float>, [SIMD3<Float>])] = [
            (SIMD3(0, 0, -1), SIMD3(0, 0, -1), [SIMD3(1, 1, 0), SIMD3(0, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 0)]),
            (SIMD3(0, -1, 0), SIMD3(0, -1, 0), [SIMD3(1, 0, 1), SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 0, 1), SIMD3(0, 0, 1), SIMD3(0, 0, 0)]),
            (SIMD3(-1, 0, 0), SIMD3(-1, 0, 0), [SIMD3(0, 1, 1), SIMD3(0, 0, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 1), SIMD3(0, 1, 0), SIMD3(0, 0, 0)]),
            (SIMD3(1, 0, 0), SIMD3(1, 0, 0), [SIMD3(1, 1, 1), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(1, 1, 1), SIMD3(1, 0, 1), SIMD3(1, 0, 0)]),
            (SIMD3(0, 1, 0), SIMD3(0, 1, 0), [SIMD3(1, 1, 1), SIMD3(0, 1, 0), SIMD3(0, 1, 1), SIMD3(1, 1, 1), SIMD3(1, 1, 0), SIMD3(0, 1, 0)]),
            (SIMD3(0, 0, 1), SIMD3(0, 0, 1), [SIMD3(1, 1, 1), SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(1, 1, 1), SIMD3(0, 1, 1), SIMD3(0, 0, 1)]),
        ]
        var result: [(Triangle, SIMD3<Float>)] = []
        for index in voxelIndices() {
            let position = SIMD3(index.x, index.y, index.z)
            let low = SIMD3<Float>(Float(position.x - least.x), Float(position.y - least.y), Float(position.z - least.z))
            for (step, normal, corners) in faces where voxels[position &+ step] == nil {
                let p = corners.map { low + $0 }
                result.append((Triangle(p[0], p[1], p[2]), normal))
                result.append((Triangle(p[3], p[4], p[5]), normal))
            }
        }
        return result
    }

    /// A surface around the solid of the surface voxels and every voxel they enclose, through the edges between
    /// the voxels' centers (marching tetrahedra).
    func surfaceTriangles() -> [(Triangle, SIMD3<Float>)] {
        let extent = voxelIndexExtent
        let low = SIMD3(extent.minimumExtent.x, extent.minimumExtent.y, extent.minimumExtent.z) &- 1
        let high = SIMD3(extent.maximumExtent.x, extent.maximumExtent.y, extent.maximumExtent.z) &+ 1
        let size = high &- low &+ 1
        func offset(_ p: SIMD3<Int32>) -> Int { Int(p.x - low.x) + Int(size.x) * (Int(p.y - low.y) + Int(size.y) * Int(p.z - low.z)) }
        // Outside: reachable from the padded corner without crossing a surface voxel.
        var outside = [Bool](repeating: false, count: Int(size.x) * Int(size.y) * Int(size.z))
        var stack = [low]
        outside[offset(low)] = true
        while let p = stack.popLast() {
            for step in [SIMD3<Int32>(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, -1, 0), SIMD3(0, 0, 1), SIMD3(0, 0, -1)] {
                let q = p &+ step
                guard all(q .>= low .& q .<= high), !outside[offset(q)], voxels[q] != 0 else { continue }
                outside[offset(q)] = true
                stack.append(q)
            }
        }
        func solid(_ p: SIMD3<Int32>) -> Bool { all(p .>= low .& p .<= high) ? !outside[offset(p)] : false }
        func center(_ p: SIMD3<Int32>) -> SIMD3<Float> { corner(of: p) + voxelExtent / 2 }
        // The cube between eight voxel centers, split into six tetrahedra around its main diagonal.
        let cube: [SIMD3<Int32>] = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                    SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(1, 1, 1), SIMD3(0, 1, 1)]
        let tetrahedra: [[Int]] = [[0, 6, 1, 2], [0, 6, 2, 3], [0, 6, 3, 7], [0, 6, 7, 4], [0, 6, 4, 5], [0, 6, 5, 1]]
        var result: [(Triangle, SIMD3<Float>)] = []
        for z in low.z..<high.z {
            for y in low.y..<high.y {
                for x in low.x..<high.x {
                    let base = SIMD3(x, y, z)
                    let inside = cube.map { solid(base &+ $0) }
                    guard inside.contains(true), inside.contains(false) else { continue }
                    let points = cube.map { center(base &+ $0) }
                    for tetrahedron in tetrahedra {
                        let ins = tetrahedron.filter { inside[$0] }, outs = tetrahedron.filter { !inside[$0] }
                        guard !ins.isEmpty, !outs.isEmpty else { continue }
                        let crossings = ins.flatMap { i in outs.map { o in (points[i] + points[o]) / 2 } }
                        let outward = outs.map { points[$0] }.reduce(.zero, +) / Float(outs.count)
                            - ins.map { points[$0] }.reduce(.zero, +) / Float(ins.count)
                        func emit(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
                            var triangle = Triangle(a, b, c)
                            var normal = triangle.crossProduct
                            if (normal * outward).sum() < 0 { triangle = Triangle(a, c, b); normal = -normal }
                            let length = (normal * normal).sum().squareRoot()
                            guard length > 0 else { return }
                            result.append((triangle, normal / length))
                        }
                        if crossings.count == 3 {
                            emit(crossings[0], crossings[1], crossings[2])
                        } else {
                            // Two in, two out: the crossings (i0o0, i0o1, i1o0, i1o1) make a quad.
                            emit(crossings[0], crossings[1], crossings[3])
                            emit(crossings[0], crossings[3], crossings[2])
                        }
                    }
                }
            }
        }
        return result
    }

    static func mesh(_ triangles: [(Triangle, SIMD3<Float>)], interleaved: Bool,
                     allocator: (any ModelMeshBufferAllocator)?) -> ModelMesh {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        positions.reserveCapacity(triangles.count * 3)
        normals.reserveCapacity(triangles.count * 3)
        for (triangle, normal) in triangles {
            positions += [triangle.a, triangle.b, triangle.c]
            normals += [normal, normal, normal]
        }
        return mesh(positions: positions, normals: normals, indices: (0..<UInt32(positions.count)).map { $0 },
                    interleaved: interleaved, allocator: allocator)
    }

    static func mesh(positions: [SIMD3<Float>], normals: [SIMD3<Float>], indices: [UInt32], interleaved: Bool,
                     allocator: (any ModelMeshBufferAllocator)?) -> ModelMesh {
        let allocator = allocator ?? ModelDataAllocator()
        func bytes(_ streams: [[SIMD3<Float>]]) -> [UInt8] {
            let stride = 12 * streams.count
            var bytes = [UInt8](repeating: 0, count: positions.count * stride)
            bytes.withUnsafeMutableBytes { buffer in
                for (s, values) in streams.enumerated() {
                    for (i, value) in values.enumerated() {
                        VertexFormat.float3.write(SIMD4(value, 0), to: buffer.baseAddress! + i * stride + 12 * s)
                    }
                }
            }
            return bytes
        }
        let descriptor: VertexDescriptor
        let buffers: [any ModelMeshBuffer]
        if interleaved {
            descriptor = VertexDescriptor(
                attributes: [VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0),
                             VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 12, bufferIndex: 0)],
                layouts: [VertexBufferLayout(stride: 24)])
            buffers = [allocator.makeBuffer(bytes: bytes([positions, normals]), type: .vertex)]
        } else {
            descriptor = VertexDescriptor(
                attributes: [VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0),
                             VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 0, bufferIndex: 1)],
                layouts: [VertexBufferLayout(stride: 12), VertexBufferLayout(stride: 12)])
            buffers = [allocator.makeBuffer(bytes: bytes([positions]), type: .vertex),
                       allocator.makeBuffer(bytes: bytes([normals]), type: .vertex)]
        }
        let material = ModelMaterial(name: interleaved ? "Octree material" : "Voxels-Material",
                                     scatteringFunction: PhysicallyPlausibleScatteringFunction())
        let submesh = ModelSubmesh(indices: indices, indexType: .uInt32, geometryType: .triangles, material: material,
                                   allocator: allocator)
        return ModelMesh(vertexBuffers: buffers, vertexCount: positions.count, descriptor: descriptor, submeshes: [submesh])
    }
}

/// Each component's absolute value.
private func magnitude(_ v: SIMD3<Float>) -> SIMD3<Float> { pointwiseMax(v, -v) }

extension Triangle {
    /// Whether the triangle and the box around `center` overlap (Akenine-Möller's separating axis test).
    func overlaps(center: SIMD3<Float>, halfExtent h: SIMD3<Float>) -> Bool {
        let v0 = a - center, v1 = b - center, v2 = c - center
        // The box's faces.
        let low = pointwiseMin(v0, pointwiseMin(v1, v2)), high = pointwiseMax(v0, pointwiseMax(v1, v2))
        if any(low .> h) || any(high .< -h) { return false }
        // The triangle's plane.
        let n = crossProduct
        let reach = (magnitude(n) * h).sum()
        if abs((n * v0).sum()) > reach { return false }
        // The cross products of the box's axes and the triangle's edges.
        let edges = [v1 - v0, v2 - v1, v0 - v2]
        for edge in edges {
            for axis in 0..<3 {
                var u = SIMD3<Float>.zero
                u[axis] = 1
                let l = SIMD3(u.y * edge.z - u.z * edge.y, u.z * edge.x - u.x * edge.z, u.x * edge.y - u.y * edge.x)
                let p0 = (l * v0).sum(), p1 = (l * v1).sum(), p2 = (l * v2).sum()
                let r = (magnitude(l) * h).sum()
                if min(p0, min(p1, p2)) > r || max(p0, max(p1, p2)) < -r { return false }
            }
        }
        return true
    }
}

extension TriangleBVH {
    /// Whether `point` is inside the closed surface the triangles make: the most of three rays from it cross the
    /// surface an odd number of times.
    func contains(_ point: SIMD3<Float>) -> Bool {
        let directions: [SIMD3<Float>] = [SIMD3(1, 0.000_123, 0.000_321), SIMD3(-0.000_231, 1, 0.000_132), SIMD3(0.000_312, -0.000_213, 1)]
        var votes = 0
        for direction in directions {
            var crossings = 0, start: Float = 0
            while let hit = closestHit(Ray(origin: point, direction: direction), minimum: start) {
                crossings += 1
                start = hit.distance + max(hit.distance, 1) * 1e-6
                if crossings > 10_000 { break }
            }
            if crossings % 2 == 1 { votes += 1 }
        }
        return votes >= 2
    }
}

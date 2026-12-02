import Foundation
import SceneCore
import SceneModel
import Testing

/// Voxel arrays against Model I/O's for the same assets and calls (`Fixtures/oracle/model-voxels.json`).
@Suite struct VoxelArrayTests {
    static let reference = Result { try DataModelReference.named("voxels") }

    static func box(_ extent: SIMD3<Float> = SIMD3(1, 1, 1), at position: SIMD3<Float> = .zero) -> ModelAsset {
        let mesh = ModelMesh.box(extent: extent)
        mesh.transform = ModelTransform(matrix: Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(position, 1)))
        let asset = ModelAsset()
        asset.add(mesh)
        return asset
    }

    static func sorted(_ indices: [VoxelIndex]) -> [Double] {
        indices.sorted { ($0.z, $0.y, $0.x, $0.w) < ($1.z, $1.y, $1.x, $1.w) }.flatMap { [$0.x, $0.y, $0.z, $0.w] }.map(Double.init)
    }

    static func shells(_ voxels: VoxelArray) -> [Double] {
        var counts: [Int32: Int] = [:]
        for index in voxels.voxelIndices() { counts[index.w, default: 0] += 1 }
        return counts.sorted { $0.key < $1.key }.flatMap { [Double($0.key), Double($0.value)] }
    }

    static func box(_ bounds: BoundingBox) -> [Float] { [bounds.min.x, bounds.min.y, bounds.min.z, bounds.max.x, bounds.max.y, bounds.max.z] }

    /// Checks everything recorded for `label` but the shells' layout, which `shells` says to check too.
    static func expect(_ voxels: VoxelArray, _ label: String, indices: Bool = true, shells: Bool = true, extent: Bool = true,
                       sourceLocation: SourceLocation = #_sourceLocation) throws {
        let reference = try reference.get()
        if extent { try expectExtent(voxels, label, sourceLocation: sourceLocation) }
        let grid = voxels.voxelBoundingBox(atIndex: .zero)
        #expect(close([grid.min.x, grid.max.x - grid.min.x], try reference.floats(label + ".grid"), tolerance: 1e-4),
                "\(label) grid", sourceLocation: sourceLocation)
        #expect(voxels.isValidSignedShellField == (try reference.flag(label + ".isValidSignedShellField")), "\(label)",
                sourceLocation: sourceLocation)
        if shells {
            #expect(Self.shells(voxels) == (try reference.values(label + ".shells")), "\(label) shells", sourceLocation: sourceLocation)
        }
        if indices {
            #expect(sorted(voxels.voxelIndices()) == (try reference.values(label + ".indices")), "\(label) indices",
                    sourceLocation: sourceLocation)
        }
    }

    static func expectExtent(_ voxels: VoxelArray, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let reference = try reference.get()
        #expect(Double(voxels.count) == (try reference.value(label + ".count")), "\(label)", sourceLocation: sourceLocation)
        let extent = voxels.voxelIndexExtent
        #expect([extent.minimumExtent, extent.maximumExtent].flatMap { [$0.x, $0.y, $0.z, $0.w] }.map(Double.init)
                == (try reference.values(label + ".extent")), "\(label) extent", sourceLocation: sourceLocation)
        #expect(close(box(voxels.voxelBoundingBox), try reference.floats(label + ".boundingBox"), tolerance: 1e-4),
                "\(label) bounding box", sourceLocation: sourceLocation)
    }

    // MARK: Voxelizing

    @Test(arguments: [("box4", SIMD3<Float>(1, 1, 1), SIMD3<Float>(0, 0, 0), Int32(4)), ("box8", SIMD3(1, 1, 1), SIMD3(0, 0, 0), 8),
                      ("box5", SIMD3(1, 1, 1), SIMD3(0, 0, 0), 5), ("box3", SIMD3(1, 1, 1), SIMD3(0, 0, 0), 3),
                      ("tall", SIMD3(1, 4, 2), SIMD3(0, 0, 0), 4), ("wide", SIMD3(4, 1, 2), SIMD3(0, 0, 0), 4),
                      ("moved", SIMD3(1, 1, 1), SIMD3(0.5, 0, 0), 4), ("far", SIMD3(1, 1, 1), SIMD3(10, 0, 0), 5),
                      ("offset", SIMD3(1, 2, 4), SIMD3(1, 2, 3), 6)])
    func surfacesVoxelizeAsModelIOs(_ label: String, _ extent: SIMD3<Float>, _ position: SIMD3<Float>, _ divisions: Int32) throws {
        try Self.expect(VoxelArray(asset: Self.box(extent, at: position), divisions: divisions, patchRadius: 0), label)
    }

    @Test func patchRadiusChangesNothing() throws {
        try Self.expect(VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0.1), "box4.patch", indices: false)
    }

    @Test func shellsSurroundTheSurface() throws {
        try Self.expect(VoxelArray(asset: Self.box(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0), "shells4")
    }

    /// Model I/O rounds its outer shells off at the box's edges and corners, where these stay square: the surface,
    /// the inner shells and the first outer one match it voxel for voxel, and its farther shells' voxels are all in
    /// this array's, among those shells.
    @Test func fartherShellsHoldModelIOs() throws {
        let voxels = VoxelArray(asset: Self.box(), divisions: 8, interiorShells: 2, exteriorShells: 3, patchRadius: 0)
        try Self.expect(voxels, "shells8", indices: false, shells: false, extent: false)
        let recorded = try Self.reference.get().values("shells8.indices").map(Int32.init)
        let theirs = stride(from: 0, to: recorded.count, by: 4).map { VoxelIndex(recorded[$0], recorded[$0 + 1], recorded[$0 + 2], recorded[$0 + 3]) }
        let ours = voxels.voxelIndices()
        #expect(Self.sorted(ours.filter { $0.w <= 1 }) == Self.sorted(theirs.filter { $0.w <= 1 }))
        let far = Set(ours.filter { $0.w >= 2 }.map { SIMD3($0.x, $0.y, $0.z) })
        #expect(theirs.filter { $0.w >= 2 }.allSatisfy { far.contains(SIMD3($0.x, $0.y, $0.z)) })
    }

    @Test func shellWidthsCountWholeVoxels() throws {
        for (inner, outer) in [(Float(0.1), Float(0.1)), (0.25, 0.25)] {
            try Self.expect(VoxelArray(asset: Self.box(), divisions: 8, interiorNBWidth: inner, exteriorNBWidth: outer, patchRadius: 0),
                            "width.\(inner).\(outer)", indices: false)
        }
        // Model I/O fills only part of the last shell of these.
        for (inner, outer) in [(Float(0.3), Float(0.3)), (0.4, 0.2)] {
            let voxels = VoxelArray(asset: Self.box(), divisions: 8, interiorNBWidth: inner, exteriorNBWidth: outer, patchRadius: 0)
            let extent = voxels.voxelIndexExtent
            let recorded = try Self.reference.get().values("width.\(inner).\(outer).extent")
            #expect([Double(extent.minimumExtent.w), Double(extent.maximumExtent.w)] == [recorded[3], recorded[7]])
        }
    }

    // MARK: Space

    @Test func locationsAndIndicesMapAsModelIOs() throws {
        let reference = try Self.reference.get()
        let voxels = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        for index in [VoxelIndex(0, 0, 0, 0), VoxelIndex(1, 2, 3, 0), VoxelIndex(1, 1, 1, -1), VoxelIndex(-1, 20, 3, 2)] {
            let label = "box4.index.\(index.x).\(index.y).\(index.z).\(index.w)"
            let location = voxels.spatialLocation(ofIndex: index)
            #expect(close([location.x, location.y, location.z], try reference.floats(label + ".spatialLocation"), tolerance: 1e-4), "\(label)")
            #expect(close(Self.box(voxels.voxelBoundingBox(atIndex: index)), try reference.floats(label + ".voxelBoundingBox"), tolerance: 1e-4))
            let exists = [(false, false, false, false), (false, false, false, true), (true, false, false, false),
                          (false, true, true, false), (true, true, true, true)].map {
                voxels.voxelExists(atIndex: index, allowAnyX: $0.0, allowAnyY: $0.1, allowAnyZ: $0.2, allowAnyShell: $0.3) ? 1.0 : 0
            }
            #expect(exists == (try reference.values(label + ".exists")), "\(label) exists")
        }
        for location in [SIMD3<Float>(0, 0, 0), SIMD3(-0.5, -0.5, -0.5), SIMD3(0.49, 0.49, 0.49), SIMD3(2, 2, 2),
                         SIMD3(-0.9, -0.85, -0.75), SIMD3(-5, 5, 0)] {
            let index = voxels.index(ofSpatialLocation: location)
            #expect([index.x, index.y, index.z, index.w].map(Double.init)
                    == (try reference.values("box4.location.\(location.x).\(location.y).\(location.z)")), "\(location)")
        }
        let within = voxels.voxels(within: VoxelIndexExtent(minimumExtent: VoxelIndex(0, 0, 0, 0), maximumExtent: VoxelIndex(2, 2, 5, 0)))
        #expect(Self.sorted(within) == (try reference.values("box4.within")))
    }

    @Test func indexDataSitsOnAGridFromTheOrigin() throws {
        let reference = try Self.reference.get()
        let shells = VoxelArray(asset: Self.box(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0)
        for (minimum, side) in [(SIMD3<Float>(-3, -3, -3), Float(0.5)), (SIMD3(2, 2, 2), 0.25), (SIMD3(-1, 5, 0), 1)] {
            let label = "data.\(minimum.x).\(minimum.y).\(minimum.z).\(side)"
            let voxels = VoxelArray(indices: shells.voxelIndices(), boundingBox: BoundingBox(min: minimum, max: minimum + 10),
                                    voxelExtent: side)
            try Self.expect(voxels, label, indices: false)
            let center = voxels.spatialLocation(ofIndex: .zero)
            #expect(close([center.x, center.y, center.z], try reference.floats(label + ".spatialLocation.0")))
            for location in [minimum, SIMD3(0, 0, 0), SIMD3(0.6, 0.6, 0.6), SIMD3(-0.5, -1, -1.25)] {
                let index = voxels.index(ofSpatialLocation: location)
                #expect([index.x, index.y, index.z, index.w].map(Double.init)
                        == (try reference.values("\(label).location.\(location.x).\(location.y).\(location.z)")), "\(label) \(location)")
            }
        }
    }

    // MARK: Changing

    @Test func setOperationsMatchByPositionAndResetShells() throws {
        func fresh() -> VoxelArray { VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0) }
        func shelled() -> VoxelArray { VoxelArray(asset: Self.box(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0) }
        let nudged = VoxelArray(asset: Self.box(at: SIMD3(0.25, 0, 0)), divisions: 4, patchRadius: 0)
        let fine = VoxelArray(asset: Self.box(), divisions: 8, patchRadius: 0)
        for (label, make, other, operation) in [("union.nudged", fresh, nudged, 0), ("intersect.nudged", fresh, nudged, 1),
                                                ("difference.nudged", fresh, nudged, 2), ("union.shells", shelled, fresh(), 0),
                                                ("intersect.shells", shelled, fresh(), 1), ("difference.shells", shelled, fresh(), 2),
                                                ("difference.plain", fresh, shelled(), 2), ("intersect.fine", fresh, fine, 1)] {
            let voxels = make()
            switch operation {
            case 0: voxels.union(with: other)
            case 1: voxels.intersect(with: other)
            default: voxels.difference(with: other)
            }
            try Self.expect(voxels, label)
        }
    }

    @Test func voxelsAreAddedByIndexAndByMesh() throws {
        let added = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        added.setVoxel(atIndex: VoxelIndex(10, 10, 10, 2))
        added.setVoxel(atIndex: VoxelIndex(1, 1, 1, 0))
        try Self.expect(added, "setVoxel")

        let kept = VoxelArray(indices: [VoxelIndex(0, 0, 0, 2)], boundingBox: BoundingBox(min: .zero, max: SIMD3(1, 1, 1)), voxelExtent: 1)
        for index in [VoxelIndex(0, 0, 0, 0), VoxelIndex(0, 0, 0, -1), VoxelIndex(4, 0, 0, 3), VoxelIndex(4, 0, 0, 1)] {
            kept.setVoxel(atIndex: index)
        }
        try Self.expect(kept, "setVoxel.kept")

        let forMesh = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        let moved = ModelMesh.box(extent: SIMD3(1, 1, 1))
        moved.transform = ModelTransform(matrix: Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0.5, 0, 0, 1)))
        forMesh.setVoxels(for: moved, divisions: 4, patchRadius: 0)
        try Self.expect(forMesh, "setVoxelsForMesh")
    }

    @Test func emptyArraysKeepTheirMakingsUntilFilled() throws {
        try Self.expectExtent(VoxelArray(indices: [], boundingBox: BoundingBox(min: SIMD3(2, 3, 4), max: SIMD3(5, 6, 7)), voxelExtent: 0.5),
                              "empty.data")
        try Self.expectExtent(VoxelArray(asset: ModelAsset(), divisions: 4, patchRadius: 0), "empty.asset")
        let emptied = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        emptied.difference(with: VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0))
        try Self.expectExtent(emptied, "empty.emptied")
    }

    @Test func signedShellFieldsTakeEachShellsDistance() throws {
        let voxels = VoxelArray(asset: Self.box(), divisions: 8, interiorShells: 2, exteriorShells: 3, patchRadius: 0)
        voxels.convertToSignedShellField()
        try Self.expect(voxels, "converted", indices: false, shells: false, extent: false)
        #expect(!voxels.voxelIndices().contains { $0.w < 0 })
        // Shells 0 and 1, which match Model I/O's before converting, match after.
        let recorded = try Self.reference.get().values("converted.shells")
        #expect(Array(Self.shells(voxels).prefix(4)) == Array(recorded.prefix(4)))
        #expect([Double(voxels.shellFieldInteriorThickness), Double(voxels.shellFieldExteriorThickness)]
                == (try Self.reference.get().values("converted.thickness")))
    }

    // MARK: Meshes

    static func expect(_ mesh: ModelMesh?, _ label: String, vertexCount: Bool = true, bounds: Bool = true,
                       sourceLocation: SourceLocation = #_sourceLocation) throws {
        let reference = try reference.get()
        let mesh = try #require(mesh, "\(label)", sourceLocation: sourceLocation)
        if vertexCount {
            #expect(Double(mesh.vertexCount) == (try reference.value(label + ".vertexCount")), "\(label)", sourceLocation: sourceLocation)
        }
        #expect(mesh.vertexDescriptor.validAttributes.map { "\($0.name) \($0.format.rawValue) \($0.offset) \($0.bufferIndex)" }
                == (try reference.text(label + ".attributes")), "\(label)", sourceLocation: sourceLocation)
        #expect(mesh.vertexDescriptor.layouts.map(\.stride).filter { $0 > 0 }.map(Double.init)
                == (try reference.values(label + ".strides")), "\(label)", sourceLocation: sourceLocation)
        let recorded = try reference.values(label + ".submeshes")
        let submesh = try #require(mesh.submeshes.first, sourceLocation: sourceLocation)
        #expect(Double(submesh.indexType.rawValue) == recorded[1] && Double(submesh.geometryType.rawValue) == recorded[2],
                "\(label)", sourceLocation: sourceLocation)
        if vertexCount { #expect(Double(submesh.indexCount) == recorded[0], "\(label)", sourceLocation: sourceLocation) }
        #expect([submesh.material?.name ?? "-"] == (try reference.text(label + ".materials")), "\(label)", sourceLocation: sourceLocation)
        if bounds {
            #expect(close(box(mesh.boundingBox), try reference.floats(label + ".boundingBox"), tolerance: 1e-4), "\(label)",
                    sourceLocation: sourceLocation)
        }
    }

    @Test func meshesHaveEachUncoveredFace() throws {
        let voxels = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        try Self.expect(voxels.mesh(), "box4.mesh")
        try Self.expect(VoxelArray(asset: Self.box(at: SIMD3(0.5, 0, 0)), divisions: 4, patchRadius: 0).mesh(), "moved.mesh")
        // The faces are Model I/O's before its smoothing: each a square of the voxel grid, facing out of its voxel.
        let mesh = try #require(voxels.mesh())
        let positions = try #require(mesh.attributeValues(named: VertexAttributeName.position)).map(\.xyz)
        let normals = try #require(mesh.attributeValues(named: VertexAttributeName.normal)).map(\.xyz)
        for start in stride(from: 0, to: positions.count, by: 3) {
            let triangle = Triangle(positions[start], positions[start + 1], positions[start + 2])
            #expect((triangle.crossProduct * normals[start]).sum() > 0)
            #expect(abs(triangle.area - 0.5) < 1e-6)
        }
        try Self.expect(VoxelArray(indices: [], boundingBox: BoundingBox(min: .zero, max: SIMD3(1, 1, 1)), voxelExtent: 1).mesh(), "empty.mesh")
    }

    @Test func coarseMeshesBoxEachVoxel() throws {
        let voxels = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        // Model I/O shares some of the boxes' corners; these keep 4 to a face.
        try Self.expect(voxels.coarseMesh(), "box4.coarseMesh", vertexCount: false)
        #expect(voxels.coarseMesh()?.submeshes.first?.indexCount == 98 * 36)
        #expect(voxels.coarseMesh()?.vertexCount == 98 * 24)
    }

    /// Model I/O's surface of a signed shell field is its own; this checks the layout, and that the surface closes
    /// around the box within a voxel of it.
    @Test func signedShellFieldMeshesAreSurfaces() throws {
        let converted = VoxelArray(asset: Self.box(), divisions: 4, patchRadius: 0)
        converted.convertToSignedShellField()
        for (voxels, label) in [(converted, "box4.converted.mesh"),
                                (VoxelArray(asset: Self.box(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0), "shells4.mesh")] {
            let mesh = try #require(voxels.mesh())
            try Self.expect(mesh, label, vertexCount: false, bounds: false)
            #expect(mesh.vertexCount > 0)
            let bounds = mesh.boundingBox
            #expect(close(Self.box(bounds), [-0.5, -0.5, -0.5, 0.5, 0.5, 0.5], tolerance: 0.25), "\(label) \(bounds)")
            // Closed: every edge is shared by two triangles.
            let positions = try #require(mesh.attributeValues(named: VertexAttributeName.position)).map(\.xyz)
            var edges: [String: Int] = [:]
            func key(_ p: SIMD3<Float>) -> String { "\((p.x * 1000).rounded()),\((p.y * 1000).rounded()),\((p.z * 1000).rounded())" }
            for start in stride(from: 0, to: positions.count, by: 3) {
                for (a, b) in [(0, 1), (1, 2), (2, 0)] {
                    let pair = [key(positions[start + a]), key(positions[start + b])].sorted()
                    edges[pair[0] + "|" + pair[1], default: 0] += 1
                }
            }
            #expect(edges.values.allSatisfy { $0 % 2 == 0 }, "\(label) is open")
        }
    }
}

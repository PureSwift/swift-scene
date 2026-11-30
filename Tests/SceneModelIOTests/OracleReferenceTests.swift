import Foundation
import Testing
import SceneModelIO

/// Checks that the committed Model I/O reference data is complete and self-consistent, so later comparisons against
/// it can trust it.
@Suite struct OracleReferenceTests {
    static let expectedCases: Set<String> = [
        "generator-box", "generator-box-segments", "generator-box-inward", "generator-sphere", "generator-hemisphere",
        "generator-cylinder", "generator-capsule", "generator-cone", "generator-plane", "generator-icosahedron",
        "asset-cube-obj", "asset-cube-obj-topology",
    ]

    @Test func everyCaseIsRecordedWithTheCurrentSchema() throws {
        let references = try OracleReference.all()
        #expect(Set(references.keys) == Self.expectedCases)
        for reference in references.values {
            #expect(reference.source.tool == "modelio-oracle")
            #expect(reference.source.schemaVersion == OracleReference.schemaVersion)
            #expect(reference.source.operatingSystem.hasPrefix("Version"))
            #expect(!reference.objects.isEmpty, "\(reference.name) has no objects")
        }
    }

    @Test(arguments: expectedCases.sorted())
    func meshesAreSelfConsistent(_ name: String) throws {
        let reference = try OracleReference.named(name)
        let meshes = reference.objects.compactMap(\.mesh)
        #expect(!meshes.isEmpty)
        for mesh in meshes {
            #expect(mesh.vertexCount > 0)
            for attribute in mesh.attributes {
                #expect(attribute.values.count == mesh.vertexCount * attribute.componentCount, "\(name): \(attribute.name)")
                #expect(attribute.values.allSatisfy { $0.isFinite }, "\(name): \(attribute.name)")
                #expect(mesh.layouts.indices.contains(attribute.bufferIndex))
                #expect(mesh.vertexBuffers.indices.contains(attribute.bufferIndex))
                // Every attribute fits within its layout's stride and its buffer.
                let layout = mesh.layouts[attribute.bufferIndex]
                #expect(attribute.offset < layout.stride)
                #expect(mesh.vertexBuffers[attribute.bufferIndex].length >= mesh.vertexCount * layout.stride)
            }
            for buffer in mesh.vertexBuffers { #expect(buffer.fnv1a64.count == 16) }
            for submesh in mesh.submeshes {
                #expect(submesh.indices.count == submesh.indexCount)
                #expect(submesh.indices.allSatisfy { Int($0) < mesh.vertexCount }, "\(name): \(submesh.name)")
            }
            // Model I/O's bounding box is exactly the extent of the vertices submeshes reference, not of every vertex
            // in the buffer (the hemisphere generator leaves unreferenced ones).
            let positions = try #require(mesh.attribute("position"))
            #expect(positions.componentCount == 3)
            let referenced = Set(mesh.submeshes.flatMap(\.indices).map(Int.init)).sorted()
            for axis in 0..<3 {
                let values = referenced.map { positions.values[$0 * 3 + axis] }
                #expect(values.min() == mesh.boundingBoxMin[axis], "\(name) axis \(axis)")
                #expect(values.max() == mesh.boundingBoxMax[axis], "\(name) axis \(axis)")
            }
        }
    }

    @Test func objCubeKeepsGroupsMaterialsAndTopology() throws {
        let triangles = try #require(OracleReference.named("asset-cube-obj").objects.compactMap(\.mesh).first)
        let polygons = try #require(OracleReference.named("asset-cube-obj-topology").objects.compactMap(\.mesh).first)
        // Six faces of four distinct corners each.
        #expect(triangles.vertexCount == 24 && polygons.vertexCount == 24)
        #expect(triangles.submeshes.map(\.material?.name) == ["red", "blue"])
        // Triangulated: two triangles per quad. Preserved topology keeps the quads.
        #expect(triangles.submeshes.map(\.indexCount) == [24, 12])
        #expect(polygons.submeshes.map(\.indexCount) == [16, 8])
    }

    @Test func hemisphereGeneratorLeavesUnreferencedVertices() throws {
        let mesh = try #require(OracleReference.named("generator-hemisphere").objects.compactMap(\.mesh).first)
        let referenced = Set(mesh.submeshes.flatMap(\.indices))
        // 45 vertices, of which only the upper 27 are indexed; the lower ones sit below the bounding box.
        #expect(mesh.vertexCount == 45 && referenced.count == 27)
        let positions = try #require(mesh.attribute("position"))
        let unreferenced = (0..<mesh.vertexCount).filter { !referenced.contains(UInt32($0)) }
        #expect(unreferenced.allSatisfy { positions.values[$0 * 3 + 1] < 0 })
        #expect(mesh.boundingBoxMin[1] >= 0)
    }

    @Test func modelIOErrorIsAValue() {
        #expect(ModelIOError.unsupported("Alembic") == .unsupported("Alembic"))
        #expect(ModelIOError.unsupported("Alembic") != .malformed("Alembic"))
    }
}

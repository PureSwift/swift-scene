import Foundation
import SceneCore
import SceneModel
import Testing

/// Loading OBJ, PLY and STL files against Model I/O's loading of the same files.
@Suite struct AssetImportTests {

    static func fixture(_ name: String) throws -> URL {
        let directory = try #require(Bundle.module.url(forResource: "assets", withExtension: nil, subdirectory: "Fixtures"))
        return directory.appendingPathComponent(name)
    }

    static let cases: [(file: String, recorded: String)] = [
        ("cube.obj", "asset-cube-obj"), ("shapes.obj", "import-shapes-obj"), ("bare.obj", "import-bare-obj"),
        ("pyramid-ascii.ply", "import-pyramid-ascii-ply"), ("pyramid-binary-little.ply", "import-pyramid-binary-little-ply"),
        ("pyramid-binary-big.ply", "import-pyramid-binary-big-ply"),
        ("tetrahedron-ascii.stl", "import-tetrahedron-ascii-stl"),
        ("tetrahedron-binary.stl", "import-tetrahedron-binary-stl"),
        ("hierarchy.usda", "import-hierarchy-usda"), ("hierarchy.usdc", "import-hierarchy-usdc"),
        ("hierarchy.usdz", "import-hierarchy-usdz"), ("zup.usda", "import-zup-usda"),
    ]

    static var arguments: [String] {
        cases.flatMap { [$0.file + " " + $0.recorded, $0.file + " " + $0.recorded + "-topology"] }
    }

    @Test(arguments: arguments)
    func importsMatchModelIO(_ argument: String) throws {
        let parts = argument.split(separator: " ").map(String.init)
        let topology = parts[1].hasSuffix("-topology")
        let asset = try ModelAsset(url: try Self.fixture(parts[0]), preserveTopology: topology)
        let recorded = try OracleReference.named(parts[1]).objects
        #expect(asset.childObjects(of: ModelObject.self).count == recorded.count, "\(argument)")
        for (object, expected) in zip(asset.childObjects(of: ModelObject.self), recorded) {
            #expect(object.path == expected.path, "\(argument)")
            #expect(Self.className(object) == expected.className, "\(argument) \(expected.path)")
            if let transform = expected.transform {
                let ours = object.transform?.matrix ?? .identity
                #expect(close(ours.columnMajorElements, transform), "\(argument) \(expected.path) transform")
            } else {
                #expect(object.transform == nil, "\(argument) \(expected.path) transform")
            }
            guard let mesh = object as? ModelMesh else { continue }
            try GeneratorTests.compare(mesh, expected, argument)
            for (submesh, expectedSubmesh) in zip(mesh.submeshes, try #require(expected.mesh).submeshes) {
                if let topology = expectedSubmesh.topology {
                    #expect(submesh.topology?.faceCorners == topology.faceTopology, "\(argument) topology")
                } else {
                    #expect(submesh.topology == nil, "\(argument) topology")
                }
                Self.compareMaterial(submesh.material, expectedSubmesh.material, argument)
            }
        }
    }

    static func className(_ object: ModelObject) -> String {
        switch object {
        case is ModelMesh: "MDLMesh"
        case is ModelCamera: "MDLCamera"
        case is ModelSkeleton: "MDLSkeleton"
        case is ModelPackedJointAnimation: "MDLPackedJointAnimation"
        default: "MDLObject"
        }
    }

    static func compareMaterial(_ material: ModelMaterial?, _ expected: OracleReference.Material?, _ label: String,
                                sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(material?.name == expected?.name, "\(label)", sourceLocation: sourceLocation)
        guard let material, let expected else { return }
        #expect(material.map(\.name) == expected.properties.map(\.name), "\(label) \(material.name)", sourceLocation: sourceLocation)
        for (property, theirs) in zip(material, expected.properties) {
            #expect(property.semantic.rawValue == theirs.semantic && property.type.rawValue == theirs.type,
                    "\(label) \(theirs.name)", sourceLocation: sourceLocation)
            if let value = theirs.float { #expect(property.floatValue == value, "\(label) \(theirs.name)", sourceLocation: sourceLocation) }
            if let value = theirs.float3 {
                #expect([property.float3Value.x, property.float3Value.y, property.float3Value.z] == value, "\(label) \(theirs.name)",
                        sourceLocation: sourceLocation)
            }
            if let value = theirs.color, let color = property.color {
                #expect([color.x, color.y, color.z, color.w] == value, "\(label) \(theirs.name)", sourceLocation: sourceLocation)
            }
            if let value = theirs.string { #expect(property.stringValue == value, "\(label) \(theirs.name)", sourceLocation: sourceLocation) }
        }
    }

    @Test func aVertexDescriptorLaysOutTheLoadedMesh() throws {
        var descriptor = VertexDescriptor()
        descriptor.attributes[0] = VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0)
        descriptor.attributes[1] = VertexAttribute(name: VertexAttributeName.normal, format: .half4, offset: 0, bufferIndex: 1)
        descriptor.attributes[2] = VertexAttribute(name: VertexAttributeName.textureCoordinate, format: .float2, offset: 8, bufferIndex: 1)
        descriptor.layouts[0] = VertexBufferLayout(stride: 12)
        descriptor.layouts[1] = VertexBufferLayout(stride: 16)
        let asset = try ModelAsset(url: try Self.fixture("cube.obj"), vertexDescriptor: descriptor)
        let recorded = try #require(OracleReference.named("import-cube-obj-descriptor").objects.first)
        try GeneratorTests.compare(try #require(asset[0] as? ModelMesh), recorded, "descriptor")
    }

    @Test func extensionListsAreModelIOs() throws {
        let reference = try DataModelReference.named("io")
        let extensions = try reference.text("extensions")
        #expect(extensions.map { ModelAsset.canImport(fileExtension: $0) ? 1.0 : 0.0 } == (try reference.values("canImport")))
        #expect(extensions.map { ModelAsset.canExport(fileExtension: $0) ? 1.0 : 0.0 } == (try reference.values("canExport")))
    }

    @Test func unsupportedFormatsSaySo() throws {
        #expect(throws: ModelIOError.self) { try ModelAsset(data: [], fileExtension: "abc", name: "a") }
        #expect(throws: ModelIOError.self) { try ModelAsset(data: [], fileExtension: "fbx", name: "a") }
        #expect(throws: ModelIOError.self) { try ModelAsset(url: URL(fileURLWithPath: "/nonexistent/file.obj")) }
    }

    @Test func resolversFindFiles() throws {
        let directory = try Self.fixture("cube.obj").deletingLastPathComponent()
        #expect(RelativeAssetResolver(asset: try Self.fixture("cube.obj")).resolve(name: "cube.mtl") != nil)
        #expect(PathAssetResolver(path: directory.path).canResolve(name: "cube.mtl"))
        #expect(!PathAssetResolver(path: directory.path).canResolve(name: "missing.mtl"))
        #expect(BundleAssetResolver(bundle: directory.path).canResolve(name: "shapes.mtl"))
    }
}

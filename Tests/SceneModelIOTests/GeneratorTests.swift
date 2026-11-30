import SceneCore
import SceneModelIO
import Testing

/// Model I/O's generated shapes, vertex for vertex and index for index against the recorded ones.
@Suite struct GeneratorTests {

    /// Each recorded generator case and the same call here.
    static func make(_ name: String) -> ModelMesh? {
        switch name {
        case "generator-box": .box(extent: SIMD3(1, 2, 3), segments: SIMD3(1, 1, 1))
        case "generator-box-segments": .box(extent: SIMD3(1, 1, 1), segments: SIMD3(2, 3, 1))
        case "generator-box-inward": .box(extent: SIMD3(1, 1, 1), segments: SIMD3(1, 1, 1), inwardNormals: true)
        case "generator-sphere": .sphere(extent: SIMD3(1, 1, 1), segments: SIMD2(8, 6))
        case "generator-hemisphere": .hemisphere(extent: SIMD3(1, 1, 1), segments: SIMD2(8, 4), cap: true)
        case "generator-cylinder": .cylinder(extent: SIMD3(1, 2, 1), segments: SIMD2(8, 2), topCap: true, bottomCap: true)
        case "generator-capsule": .capsule(extent: SIMD3(1, 2, 1), cylinderSegments: SIMD2(8, 2), hemisphereSegments: 3)
        case "generator-cone": .cone(extent: SIMD3(1, 2, 1), segments: SIMD2(8, 2), cap: true)
        case "generator-plane": .plane(extent: SIMD3(2, 0, 1), segments: SIMD2(2, 3))
        case "generator-icosahedron": .icosahedron(extent: SIMD3(1, 1, 1))
        default: nil
        }
    }

    /// Each variant in the files of several, by file and label.
    static func make(_ file: String, _ label: String) -> ModelMesh? {
        switch (file, label) {
        case ("generators-box", "lines"): .box(extent: SIMD3(1, 2, 3), geometryType: .lines)
        case ("generators-box", "quads"): .box(extent: SIMD3(1, 2, 3), segments: SIMD3(2, 1, 1), geometryType: .quads)
        case ("generators-box", "quads-inward"): .box(extent: SIMD3(1, 1, 1), inwardNormals: true, geometryType: .quads)
        case ("generators-box", "segments-3-1-2"): .box(extent: SIMD3(2, 1, 3), segments: SIMD3(3, 1, 2))
        case ("generators-sphere", "sphere-5-3-elliptical"): .sphere(extent: SIMD3(1, 2, 3), segments: SIMD2(5, 3))
        case ("generators-sphere", "sphere-inward"): .sphere(extent: SIMD3(1, 1, 1), segments: SIMD2(6, 4), inwardNormals: true)
        case ("generators-sphere", "sphere-lines"): .sphere(extent: SIMD3(1, 1, 1), segments: SIMD2(4, 3), geometryType: .lines)
        case ("generators-sphere", "hemisphere-6-3-cap"): .hemisphere(extent: SIMD3(1, 1, 1), segments: SIMD2(6, 3), cap: true)
        case ("generators-sphere", "hemisphere-6-3-open"): .hemisphere(extent: SIMD3(1, 1, 1), segments: SIMD2(6, 3), cap: false)
        case ("generators-sphere", "hemisphere-8-4-open"): .hemisphere(extent: SIMD3(1, 1, 1), segments: SIMD2(8, 4), cap: false)
        case ("generators-sphere", "hemisphere-5-4-elliptical"): .hemisphere(extent: SIMD3(2, 1, 1), segments: SIMD2(5, 4), cap: true)
        case ("generators-sphere", "hemisphere-inward"):
            .hemisphere(extent: SIMD3(1, 1, 1), segments: SIMD2(6, 4), inwardNormals: true, cap: true)
        case ("generators-cylinder", "open"): .cylinder(extent: SIMD3(1, 2, 1), segments: SIMD2(6, 1), topCap: false, bottomCap: false)
        case ("generators-cylinder", "top"): .cylinder(extent: SIMD3(1, 2, 1), segments: SIMD2(6, 1), topCap: true, bottomCap: false)
        case ("generators-cylinder", "bottom"): .cylinder(extent: SIMD3(1, 2, 1), segments: SIMD2(6, 1), topCap: false, bottomCap: true)
        case ("generators-cylinder", "elliptical-6-3"): .cylinder(extent: SIMD3(1, 3, 2), segments: SIMD2(6, 3))
        case ("generators-cylinder", "inward"): .cylinder(extent: SIMD3(1, 2, 1), segments: SIMD2(5, 2), inwardNormals: true)
        case ("generators-cylinder", "lines"): .cylinder(extent: SIMD3(1, 2, 1), segments: SIMD2(4, 1), geometryType: .lines)
        case ("generators-capsule", "tall-8-2-3"): .capsule(extent: SIMD3(1, 4, 1), cylinderSegments: SIMD2(8, 2), hemisphereSegments: 3)
        case ("generators-capsule", "elliptical-6-3-2"):
            .capsule(extent: SIMD3(2, 5, 1), cylinderSegments: SIMD2(6, 3), hemisphereSegments: 2)
        case ("generators-capsule", "short-8-1-1"): .capsule(extent: SIMD3(1, 2, 1), cylinderSegments: SIMD2(8, 1), hemisphereSegments: 1)
        case ("generators-capsule", "squat"): .capsule(extent: SIMD3(1, 1, 1), cylinderSegments: SIMD2(4, 1), hemisphereSegments: 2)
        case ("generators-capsule", "squat-4-3-3"): .capsule(extent: SIMD3(1, 1, 1), cylinderSegments: SIMD2(4, 3), hemisphereSegments: 3)
        case ("generators-capsule", "squat-ellipsoid-elliptical"):
            .capsule(extent: SIMD3(2, 0.5, 1), cylinderSegments: SIMD2(5, 2), hemisphereSegments: 2)
        case ("generators-capsule", "squat-elliptical-6-2-4"):
            .capsule(extent: SIMD3(2, 1.5, 1), cylinderSegments: SIMD2(6, 2), hemisphereSegments: 4)
        case ("generators-capsule", "inward"):
            .capsule(extent: SIMD3(1, 3, 1), cylinderSegments: SIMD2(5, 2), hemisphereSegments: 2, inwardNormals: true)
        case ("generators-cone", "8-3"): .cone(extent: SIMD3(1, 2, 1), segments: SIMD2(8, 3))
        case ("generators-cone", "wide-6-1"): .cone(extent: SIMD3(2, 1, 2), segments: SIMD2(6, 1))
        case ("generators-cone", "elliptical-4-2"): .cone(extent: SIMD3(1, 3, 2), segments: SIMD2(4, 2))
        case ("generators-cone", "tall-4-1"): .cone(extent: SIMD3(1, 4, 1), segments: SIMD2(4, 1))
        case ("generators-cone", "open"): .cone(extent: SIMD3(1, 2, 1), segments: SIMD2(6, 2), cap: false)
        case ("generators-cone", "inward"): .cone(extent: SIMD3(1, 2, 1), segments: SIMD2(6, 2), inwardNormals: true)
        case ("generators-plane", "yz"): .plane(extent: SIMD3(0, 1, 2), segments: SIMD2(3, 2))
        case ("generators-plane", "xy"): .plane(extent: SIMD3(3, 2, 0), segments: SIMD2(1, 2))
        case ("generators-plane", "cube"): .plane(extent: SIMD3(2, 2, 2))
        case ("generators-plane", "quads"): .plane(extent: SIMD3(2, 0, 1), segments: SIMD2(2, 2), geometryType: .quads)
        case ("generators-plane", "lines"): .plane(extent: SIMD3(2, 0, 1), segments: SIMD2(2, 1), geometryType: .lines)
        case ("generators-icosahedron", "elliptical"): .icosahedron(extent: SIMD3(1, 2, 3))
        case ("generators-icosahedron", "inward"): .icosahedron(extent: SIMD3(1, 1, 1), inwardNormals: true)
        case ("generators-icosahedron", "lines"): .icosahedron(extent: SIMD3(1, 1, 1), geometryType: .lines)
        case ("generators-class-methods", "newBox"): .newBox(dimensions: SIMD3(1, 2, 3), segments: SIMD3(1, 2, 1))
        case ("generators-class-methods", "newEllipsoid"):
            .newEllipsoid(radii: SIMD3(1, 2, 1), radialSegments: 6, verticalSegments: 4, hemisphere: false)
        case ("generators-class-methods", "newEllipsoid-hemisphere"):
            .newEllipsoid(radii: SIMD3(1, 1, 1), radialSegments: 6, verticalSegments: 4, hemisphere: true)
        case ("generators-class-methods", "newCylinder"):
            .newCylinder(height: 2, radii: SIMD2(1, 0.5), radialSegments: 6, verticalSegments: 2)
        case ("generators-class-methods", "newCapsule"):
            .newCapsule(height: 4, radii: SIMD2(1, 1), radialSegments: 6, verticalSegments: 2, hemisphereSegments: 2)
        case ("generators-class-methods", "newEllipticalCone"):
            .newEllipticalCone(height: 2, radii: SIMD2(1, 0.5), radialSegments: 6, verticalSegments: 2)
        case ("generators-class-methods", "newPlane"): .newPlane(dimensions: SIMD2(2, 1), segments: SIMD2(2, 1))
        case ("generators-class-methods", "newIcosahedron"): .newIcosahedron(radius: 2)
        case ("generators-class-methods", "newIcosahedron-default"): .newIcosahedron(radius: 1)
        default: nil
        }
    }

    static let variantFiles = ["generators-box", "generators-sphere", "generators-cylinder", "generators-capsule",
                               "generators-cone", "generators-plane", "generators-icosahedron", "generators-class-methods"]

    /// Every variant, as "file label".
    static var variants: [String] {
        get throws {
            try variantFiles.flatMap { file in try OracleReference.named(file).objects.compactMap { $0.label.map { "\(file) \($0)" } } }
        }
    }

    static var cases: [String] {
        OracleReferenceTests.expectedCases.filter { $0.hasPrefix("generator-") }.sorted()
    }

    @Test(arguments: try variants)
    func generatorVariantsMatchModelIO(_ variant: String) throws {
        let parts = variant.split(separator: " ", maxSplits: 1).map(String.init)
        let recorded = try #require(OracleReference.named(parts[0]).objects.first { $0.label == parts[1] })
        let mesh = try #require(Self.make(parts[0], parts[1]), "No generator for \(variant)")
        try Self.compare(mesh, recorded, variant)
    }

    @Test(arguments: cases)
    func generatorsMatchModelIO(_ name: String) throws {
        let recorded = try #require(OracleReference.named(name).objects.first)
        let mesh = try #require(Self.make(name), "No generator for \(name)")
        try Self.compare(mesh, recorded, name)
    }

    /// Compares everything recorded; `skip` leaves out attribute values of vertices it's true for, by index and
    /// recorded position.
    static func compare(_ mesh: ModelMesh, _ recorded: OracleReference.Object, _ name: String,
                        skip: (Int, SIMD3<Float>) -> Bool = { _, _ in false },
                        sourceLocation: SourceLocation = #_sourceLocation) throws {
        let expected = try #require(recorded.mesh)
        let recordedPositions = try #require(expected.attribute("position")).values
        #expect(mesh.name == recorded.name)
        #expect(mesh.vertexCount == expected.vertexCount)
        #expect(mesh.vertexDescriptor.validAttributes.map(\.name) == expected.attributes.map(\.name))
        #expect(mesh.vertexBuffers.map(\.length) == expected.vertexBuffers.map(\.length))
        for attribute in expected.attributes {
            let values = try #require(mesh.attributeValues(named: attribute.name))
            let mine = values.flatMap { value in (0..<attribute.componentCount).map { value[$0] } }
            let mismatch = zip(mine, attribute.values).enumerated().first { item in
                let vertex = item.offset / attribute.componentCount
                let position = vertex * 3 + 2 < recordedPositions.count
                    ? SIMD3(recordedPositions[vertex * 3], recordedPositions[vertex * 3 + 1], recordedPositions[vertex * 3 + 2])
                    : SIMD3<Float>.zero
                return !skip(vertex, position) && abs(item.element.0 - item.element.1) > 1e-5
            }
            #expect(mismatch == nil, "\(name) \(attribute.name): first mismatch at \(mismatch.map { $0.offset / attribute.componentCount } ?? -1): \(mismatch.map { "\($0.element)" } ?? "")")
        }
        #expect(mesh.submeshes.count == expected.submeshes.count)
        for (submesh, recordedSubmesh) in zip(mesh.submeshes, expected.submeshes) {
            #expect(submesh.name == recordedSubmesh.name, "\(name)")
            #expect(submesh.geometryType.rawValue == recordedSubmesh.geometryType, "\(name)")
            #expect(submesh.indexType.rawValue == recordedSubmesh.indexType, "\(name)")
            #expect(submesh.indices == recordedSubmesh.indices, "\(name) indices")
            #expect(submesh.material?.name == recordedSubmesh.material?.name, "\(name)")
        }
        #expect(close([mesh.boundingBox.min.x, mesh.boundingBox.min.y, mesh.boundingBox.min.z], expected.boundingBoxMin), "\(name)")
        #expect(close([mesh.boundingBox.max.x, mesh.boundingBox.max.y, mesh.boundingBox.max.z], expected.boundingBoxMax), "\(name)")
    }
}

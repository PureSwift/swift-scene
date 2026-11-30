import SceneCore
import SceneGraph
@testable import SceneFormats
import Testing

/// The PLY and STL documents, their scene decoders, and writing them back out.
@Suite struct PLYSTLTests {

    static let asciiPLY = """
    ply
    format ascii 1.0
    comment a quad and a triangle
    element vertex 5
    property float x
    property float y
    property float z
    property uchar red
    property uchar green
    property uchar blue
    property float s
    property float t
    element face 2
    property list uchar int vertex_indices
    end_header
    0 0 0 255 0 0 0 0
    1 0 0 0 255 0 1 0
    1 1 0 0 0 255 1 1
    0 1 0 255 255 255 0 1
    2 0 0 0 0 0 1 0
    4 0 1 2 3
    3 1 4 2

    """

    @Test func plyReadsEveryFormatTheSame() throws {
        let ascii = try PLYDocument(Array(Self.asciiPLY.utf8))
        #expect(ascii.format == .ascii && ascii.comments == ["a quad and a triangle"])
        #expect(ascii.element(named: "vertex")?.scalars("red") == [255, 0, 0, 255, 0])
        #expect(ascii.element(named: "face")?.lists("vertex_indices") == [[0, 1, 2, 3], [1, 4, 2]])
        for format in [PLYDocument.Format.binaryLittleEndian, .binaryBigEndian, .ascii] {
            var written = ascii
            written.format = format
            let read = try PLYDocument(written.serialized())
            #expect(read.elements == ascii.elements, "\(format)")
        }
    }

    @Test func plyBecomesASceneWithColorsAndFlippedCoordinates() throws {
        let scene = try PLYDecoder().decodeScene(Array(Self.asciiPLY.utf8))
        let mesh = try #require(scene.rootNode.children.first?.geometry?.mesh)
        #expect(mesh.vertexCount == 5)
        // The quad is fanned, then the triangle.
        let indices = try #require(mesh.indices)
        #expect((0..<indices.count).map { indices[$0] } == [0, 1, 2, 0, 2, 3, 1, 4, 2])
        let color = try #require(mesh.streams.first { $0.semantic == .color })
        #expect(Array(color.data.prefix(8)) == [1, 0, 0, 1, 0, 1, 0, 1])
        let coordinates = try #require(mesh.streams.first { $0.semantic == .textureCoordinate(0) })
        #expect(Array(coordinates.data.prefix(4)) == [0, 1, 1, 1])
        #expect(mesh.streams.contains { $0.semantic == .normal })
    }

    @Test func plyRejectsWhatIsNotPLY() {
        #expect(throws: SceneFormatError.self) { try PLYDocument(Array("solid x\n".utf8)) }
        #expect(throws: SceneFormatError.self) { try PLYDocument(Array("ply\nformat ascii 1.0\nelement vertex 2\nproperty float x\nend_header\n1\n".utf8)) }
    }

    static let asciiSTL = """
    solid wedge
      facet normal 0 0 1
        outer loop
          vertex 0 0 0
          vertex 1 0 0
          vertex 0 1 0
        endloop
      endfacet
      facet normal 0 0 0
        outer loop
          vertex 0 0 0
          vertex 0 1 0
          vertex 0 0 1
        endloop
      endfacet
    endsolid wedge

    """

    @Test func stlReadsBothFormsTheSame() throws {
        let ascii = try STLDocument(Array(Self.asciiSTL.utf8))
        #expect(ascii.name == "wedge" && !ascii.isBinary && ascii.facets.count == 2)
        let binary = try STLDocument(ascii.serialized(binary: true))
        #expect(binary.isBinary && binary.name == "wedge" && binary.facets == ascii.facets)
        let text = try STLDocument(binary.serialized(binary: false))
        #expect(!text.isBinary && text.facets == ascii.facets)
    }

    @Test func stlBecomesFlatTriangles() throws {
        let scene = try STLDecoder().decodeScene(Array(Self.asciiSTL.utf8))
        let node = try #require(scene.rootNode.children.first)
        #expect(node.name == "wedge")
        let mesh = try #require(node.geometry?.mesh)
        #expect(mesh.vertexCount == 6)
        let normals = try #require(mesh.streams.first { $0.semantic == .normal })
        // A zero facet normal is made from the triangle.
        #expect(Array(normals.data[9..<12]) == [1, 0, 0])
    }

    static let numbers: [(Float, String)] = [
        (0, "0"), (-0.0, "-0"), (1, "1"), (0.8, "0.8"), (1.5, "1.5"), (Float(1) / 3, "0.333333"), (123456, "123456"),
        (1234567, "1.23457e+06"), (0.0001, "0.0001"), (0.00001, "1e-05"), (-2.5, "-2.5"),
    ]

    @Test(arguments: numbers)
    func numbersAreWrittenAsPercentG(value: Float, text: String) {
        #expect(value.gText == text)
    }
}

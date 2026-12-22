import Foundation
import Testing
@testable import SceneReality
import SceneCore

@Suite("Meshes, materials and textures")
@MainActor
struct ResourceTests {

    @Test("Generated shapes have RealityKit's sizes and one material")
    func generated() {
        let box = MeshResource.generateBox(width: 1, height: 2, depth: 3)
        #expect(close(box.bounds.min, SIMD3(-0.5, -1, -1.5)))
        #expect(close(box.bounds.max, SIMD3(0.5, 1, 1.5)))
        #expect(box.expectedMaterialCount == 1)
        #expect(MeshResource.generateBox(width: 1, height: 1, depth: 1, splitFaces: true).expectedMaterialCount == 6)

        let sphere = MeshResource.generateSphere(radius: 2)
        #expect(close(sphere.bounds.extents, SIMD3(repeating: 4), 1e-2))

        let wall = MeshResource.generatePlane(width: 2, height: 4)
        #expect(close(wall.bounds.extents, SIMD3(2, 4, 0)))
        let floor = MeshResource.generatePlane(width: 2, depth: 4)
        #expect(close(floor.bounds.extents, SIMD3(2, 0, 4)))

        let cylinder = MeshResource.generateCylinder(height: 2, radius: 0.5)
        #expect(close(cylinder.bounds.min.y, -1) && close(cylinder.bounds.max.y, 1))
        #expect(cylinder.expectedMaterialCount == 1)
        let cone = MeshResource.generateCone(height: 2, radius: 0.5)
        #expect(close(cone.bounds.extents, SIMD3(1, 2, 1), 1e-2))
    }

    @Test("Descriptors make meshes of triangles, quads and polygons, a part for each one's materials")
    func descriptors() throws {
        var quad = MeshDescriptor(name: "quad")
        quad.positions = MeshBuffers.Positions([SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0)])
        quad.textureCoordinates = MeshBuffers.TextureCoordinates([SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)])
        quad.primitives = .trianglesAndQuads(triangles: [0, 1, 2], quads: [0, 1, 2, 3])
        quad.materials = .perFace([0, 1])

        var pentagon = MeshDescriptor(name: "pentagon")
        pentagon.positions = MeshBuffers.Positions((0..<5).map { i -> SIMD3<Float> in
            let angle = Float(i) * 2 * .pi / 5
            return SIMD3(cos(angle), sin(angle), 2)
        })
        pentagon.primitives = .polygons([5], [0, 1, 2, 3, 4])

        let mesh = try MeshResource.generate(from: [quad, pentagon])
        // Each part has its own vertices: three and four of the quad's, then the pentagon's five.
        #expect(mesh.mesh.vertexCount == 12)
        #expect(mesh.expectedMaterialCount == 2)
        // The quad's triangle, its two of the second material, then the pentagon's three of the first.
        #expect(mesh.mesh.submeshes.map(\.range.count) == [3, 6, 9])
        #expect(mesh.mesh.submeshes.map(\.materialIndex) == [0, 1, 0])
        let normals = try #require(mesh.mesh.stream(.normal))
        #expect(close(SIMD3(normals.data[0], normals.data[1], normals.data[2]), SIMD3(0, 0, 1)))
        // RealityKit's texture coordinates run up from the bottom; swift-scene's down from the top.
        let uvs = try #require(mesh.mesh.stream(.textureCoordinate(0)))
        #expect(uvs.data[0...1] == [0, 1])
        #expect(close(mesh.bounds.max, SIMD3(1, 1, 2)))
    }

    @Test("Bad descriptors throw")
    func badDescriptors() {
        var descriptor = MeshDescriptor(name: "bad")
        descriptor.positions = MeshBuffers.Positions([SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)])
        descriptor.primitives = .triangles([0, 1, 7])
        #expect(throws: RealityKitError.self) { try MeshResource.generate(from: [descriptor]) }
        descriptor.primitives = .triangles([0, 1])
        #expect(throws: RealityKitError.self) { try MeshResource.generate(from: [descriptor]) }
        descriptor.primitives = .triangles([0, 1, 2])
        descriptor.materials = .perFace([])
        #expect(throws: RealityKitError.self) { try MeshResource.generate(from: [descriptor]) }
    }

    @Test("Materials become the descriptors the backends draw")
    func materials() {
        let simple = SimpleMaterial(color: .red, roughness: 0.25, isMetallic: true).descriptor
        #expect(simple.lightingModel == .physicallyBased)
        #expect(simple.diffuse.color == SIMD4(1, 0, 0, 1))
        #expect(simple.metalness.contents == .scalar(1))
        #expect(simple.roughness.contents == .scalar(0.25))

        var unlit = UnlitMaterial(color: .blue)
        unlit.faceCulling = .none
        #expect(unlit.descriptor.lightingModel == .unlit)
        #expect(unlit.descriptor.isDoubleSided)

        var pbr = PhysicallyBasedMaterial()
        pbr.baseColor = .init(tint: .white)
        pbr.emissiveColor = .init(color: .white)
        pbr.emissiveIntensity = 2
        pbr.blending = .transparent(opacity: 0.5)
        pbr.faceCulling = .front
        let descriptor = pbr.descriptor
        #expect(descriptor.emission.color == SIMD4(2, 2, 2, 1))
        #expect(descriptor.alphaMode == .blend)
        #expect(descriptor.transparency == 0.5)
        #expect(descriptor.cullMode == .front)
        #expect(descriptor.isTranslucent)

        pbr.blending = .opaque
        pbr.opacityThreshold = 0.5
        #expect(pbr.descriptor.alphaMode == .mask(cutoff: 0.5))
    }

    @Test("A bare material's matte, as RealityKit's are, and a simple one made with a colour's polished")
    func defaultRoughness() {
        #expect(SimpleMaterial().descriptor.roughness.contents == .scalar(1) && PhysicallyBasedMaterial().descriptor.roughness.contents == .scalar(1))
        #expect(SimpleMaterial(color: .red, isMetallic: false).descriptor.roughness.contents == .scalar(0))
        #expect(SimpleMaterial().descriptor.metalness.contents == .scalar(0) && PhysicallyBasedMaterial().descriptor.metalness.contents == .scalar(0))
    }

    @Test("Textures carry their image into materials, and replacing one changes them")
    func textures() throws {
        let red = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 0, 0, 255])
        let texture = try TextureResource.generate(from: red, options: .init(semantic: .color))
        #expect(texture.width == 1)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(texture: .init(texture))
        #expect(material.descriptor.diffuse.contents == .texture(.image(red)))

        let green = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [0, 255, 0, 255, 0, 255, 0, 255])
        try texture.replace(withImage: green, options: .init(semantic: .color))
        #expect(material.descriptor.diffuse.contents == .texture(.image(green)))
    }

    @Test("Whether a texture's image is opaque is found once, and again when the image is replaced")
    func textureOpacity() throws {
        let solid = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 0, 0, 255])
        let texture = try TextureResource.generate(from: solid, options: .init(semantic: .color))
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(texture: .init(texture))
        #expect(texture.isOpaque)
        #expect(!material.descriptor.diffuse.hasTranslucentImage)

        let faded = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 0, 0, 128])
        try texture.replace(withImage: faded, options: .init(semantic: .color))
        #expect(!texture.isOpaque)
        #expect(material.descriptor.diffuse.hasTranslucentImage)
    }
}

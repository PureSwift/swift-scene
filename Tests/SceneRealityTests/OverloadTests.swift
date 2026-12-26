import Foundation
import SceneCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Metal)
import Metal
#endif
#if canImport(Spatial)
import Spatial
#endif
@testable import SceneReality
import SceneRealityPhysics
import SceneRealityText
import Testing

/// What RealityKit has in more than one form: each does what the others do.
@MainActor
@Suite struct OverloadTests {

    struct First: Component, Equatable { var value = 1 }
    struct Second: Component, Equatable { var value = 2 }

    @Test func boxes() {
        let box = BoundingBox(min: .zero, max: SIMD3(1, 1, 1))
        #expect(box.contains(BoundingBox(min: SIMD3(0.2, 0, 0.2), max: SIMD3(1, 0.5, 0.5))) && !box.contains(BoundingBox(min: SIMD3(0.5, 0.5, 0.5), max: SIMD3(1.5, 0.6, 0.6))))
        #expect(!box.contains(BoundingBox.empty) && box.contains(box))
        #expect(box.union(SIMD3(2, 0.5, -1)) == BoundingBox(min: SIMD3(0, 0, -1), max: SIMD3(2, 1, 1)))
    }

    @Test func components() {
        let entity = Entity(components: First(), Second(value: 5))
        #expect(entity.components[First.self]?.value == 1 && entity.components[componentType: Second.self]?.value == 5)
        let type: any Component.Type = First.self
        #expect(entity.components[type] as? First == First())
        entity.components[type] = First(value: 3)
        entity.components[componentType: Second.self]?.value += 1
        #expect(entity.components[First.self]?.value == 3 && entity.components[Second.self]?.value == 6)
        entity.components[type] = nil
        #expect(!entity.components.has(First.self) && Entity(components: []).components.count == Entity().components.count)
    }

    @Test func childrenAndAnchors() {
        let parent = Entity(), all = ["a", "b", "c"].map { name in let entity = Entity(); entity.name = name; return entity }, new = Entity()
        parent.children.append(contentsOf: all)
        new.name = "new"
        parent.children[1] = new
        #expect(parent.children.map(\.name) == ["a", "new", "c"] && all[1].parent == nil)
        parent.children[0] = all[0]
        #expect(parent.children.map(\.name) == ["a", "new", "c"])

        let scene = ARView(frame: .zero, backend: HeadlessRenderBackend()).scene
        let anchors: [any HasAnchoring] = ["a", "b", "c"].map { name in let anchor = AnchorEntity(); anchor.name = name; return anchor }
        scene.anchors.append(contentsOf: anchors)
        let other = AnchorEntity()
        other.name = "new"
        scene.anchors[1] = other
        #expect(scene.anchors.map { ($0 as Entity).name } == ["a", "new", "c"] && (anchors[1] as Entity).scene == nil)
        scene.anchors.replaceAll(Array(anchors.reversed()))
        #expect(scene.anchors.map { ($0 as Entity).name } == ["c", "b", "a"] && other.scene == nil)
    }

    @Test func pinsAreASet() {
        let entity = Entity(), pin = entity.pins.set(named: "a"), other = entity.pins.set(named: "b")
        #expect(entity.components[GeometricPinsComponent.self]?.pins == [other, pin])
    }

    @Test func configurationsByTheirNames() throws {
        typealias Catalog = Entity.ConfigurationCatalog
        let red = Catalog.Configuration(id: "red"), blue = Catalog.Configuration(id: "blue")
        let set = try Catalog.ConfigurationSet(id: "colour", configurations: ["red": red, "blue": blue], defaultConfigurationId: "red")
        #expect(set.defaultConfiguration.id == "red" && set.configurations.count == 2)
        #expect(try Catalog.ConfigurationSet(id: "colour", configurations: ["red": red, "blue": blue]).defaultConfiguration.id == "blue")
        #expect(throws: (any Error).self) { try Catalog.ConfigurationSet(id: "colour", configurations: ["red": red], defaultConfigurationId: "green") }
        #expect(throws: (any Error).self) { try Catalog.ConfigurationSet(id: "colour", configurations: [String: Catalog.Configuration]()) }
        let catalog = try Catalog(configurationSets: ["colour": set], combinations: [.init(entity: Entity(), configurationSpecifications: ["colour": "red"])])
        #expect(catalog.configurationSets["colour"]?.id == "colour")
        #expect(throws: (any Error).self) {
            try Catalog(configurationSets: ["colour": set], combinations: [.init(entity: Entity(), configurationSpecifications: ["colour": "green"])])
        }
    }

    @Test func shapesMeshesAtOnce() {
        func now() -> MeshResource { MeshResource(shape: .generateBox(size: SIMD3(1, 2, 3))) }
        #expect(now().bounds.extents == SIMD3(1, 2, 3))
    }

    @Test func referencesLoadAtOnce() throws {
        let entity = Entity()
        #expect(throws: (any Error).self) { try ReferenceComponent.loadReference(at: entity) }
        entity.components.set(ReferenceComponent(named: "nothing", in: .module))
        #expect(throws: (any Error).self) { try ReferenceComponent.loadReference(at: entity) }
        #expect(entity.components[ReferenceComponent.self]?.state == .notLoaded && entity.children.isEmpty)
    }

    #if canImport(CoreGraphics)
    @Test func texturesAtOnce() throws {
        let buffer = ImageBuffer(width: 2, height: 2, format: .rgba8, pixels: (0 ..< 4).flatMap { [UInt8($0 * 60), 0, 255, 255] })
        let image = try #require(buffer.cgImage), options = TextureResource.CreateOptions(semantic: .color)
        func now() throws -> [TextureResource] {
            [try TextureResource(image: image, options: options), try .cube(slices: Array(repeating: image, count: 6), options: options),
             try .texture2DArray(slices: [image, image], options: options), try .texture3D(slices: [image, image, image], options: options)]
        }
        let made = try now()
        #expect(made.map(\.width) == [2, 2, 2, 2] && made.map(\.images.count) == [1, 6, 2, 3] && made.allSatisfy { $0.images[0].pixels == buffer.pixels })
        func sky() throws -> EnvironmentResource { try EnvironmentResource(equirectangular: image, options: .init()) }
        #expect(throws: Never.self) { _ = try sky() }

        #if canImport(Metal)
        // Big enough that its mipmaps aren't made by the time it's read, if they aren't waited for.
        let size = 1024, large = ImageBuffer(width: size, height: size, format: .rgba8, pixels: [UInt8](repeating: 255, count: size * size * 4))
        let device = try #require(MTLCreateSystemDefaultDevice())
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: true)
        description.storageMode = .shared
        description.usage = [.shaderRead, .renderTarget]
        let texture = try #require(device.makeTexture(descriptor: description)), source = try TextureResource(image: large, options: options)
        func copy() throws { try source.copy(to: texture) }
        try copy()
        var first = [UInt8](repeating: 0, count: 4), last = first
        texture.getBytes(&last, bytesPerRow: 4, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: texture.mipmapLevelCount - 1)
        texture.getBytes(&first, bytesPerRow: 4 * size, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
        #expect(first == [255, 255, 255, 255] && last == first, "\(last)")
        #endif
    }
    #endif

    #if canImport(Metal)
    @Test func metalFunctionsAreFoundByName() throws {
        let library = try #require(MTLCreateSystemDefaultDevice()).makeLibrary(source: "[[visible]] void something() {}", options: nil)
        #expect(throws: CustomMaterialError.surfaceShaderFunctionNotFound) {
            try CustomMaterial(surfaceShader: .init(named: "nothing", in: library), lightingModel: .lit)
        }
        #expect(throws: CustomMaterialError.geometryModifierFunctionNotFound) {
            try CustomMaterial(from: SimpleMaterial(), geometryModifier: .init(named: "nothing", in: library))
        }
        // One that's there is kept for a backend that draws with Metal, and named in the material's shader modifier.
        let material = try CustomMaterial(surfaceShader: .init(named: "something", in: library, constantValues: MTLFunctionConstantValues()), lightingModel: .lit)
        let surface = try #require(material.descriptor.shaderModifiers[.surface])
        #expect(surface.contains("#pragma scene_metal surface f") && surface.contains(" something\n"))
        #expect(material.surfaceShader == CustomMaterial.SurfaceShader(named: "something", in: library))
    }
    #endif

    #if canImport(Spatial)
    @Test func spatialsTransforms() {
        let transform = Transform(projectiveTransform: ProjectiveTransform3D(scale: Size3D(width: 2, height: 2, depth: 2), translation: Vector3D(x: 1, y: 2, z: 3)))
        #expect(transform.translation == SIMD3(1, 2, 3) && (transform.scale - SIMD3(2, 2, 2)).length < 1e-5)
    }
    #endif
}

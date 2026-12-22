import Foundation
import Testing
@testable import SceneReality
@testable import SceneRealityText
import SceneRealityPhysics
import SceneCore
import SceneSDL
import SDL3Swift
#if canImport(SwiftUI)
import SwiftUI
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif

#if canImport(SwiftUI)
private typealias ShapePath = SwiftUI.Path
#else
private typealias ShapePath = SceneRealityText.Path
#endif

private extension RealityColor {
    /// As parameters take it.
    var asParameter: RealityCGColor {
        #if canImport(CoreGraphics)
        cgColor
        #else
        self
        #endif
    }
}

@Suite("Shapes given depth")
@MainActor
struct ExtrusionTests {

    private let square = ShapePath(CGRect(x: 0, y: 0, width: 1, height: 1))

    /// The volume a mesh encloses: right only when it's closed and wound outward.
    private func volume(_ mesh: MeshResource) -> Float {
        let buffer = mesh.mesh, p = buffer.positions
        return buffer.submeshes.flatMap { buffer.triangles(in: $0) }.reduce(0) { $0 + p[$1.x].dot(p[$1.y].cross(p[$1.z])) / 6 }
    }

    /// Whether every triangle faces the way its normals do.
    private func facesOut(_ mesh: MeshResource) -> Bool {
        mesh.contents.models.flatMap { Array($0.parts) }.allSatisfy { part in
            let p = part.positions.elements, n = part.normals?.elements ?? [], t = part.triangleIndices?.elements.map(Int.init) ?? []
            return stride(from: 0, to: t.count, by: 3).allSatisfy { i in
                (p[t[i + 1]] - p[t[i]]).cross(p[t[i + 2]] - p[t[i]]).dot(n[t[i]] + n[t[i + 1]] + n[t[i + 2]]) > -1e-6
            }
        }
    }

    @Test("A shape's as deep as RealityKit makes it, its chamfers beyond its ends, in the same parts")
    func linear() async throws {
        var mesh = try await MeshResource(extruding: square)
        func now() throws -> [MeshResource] { [try MeshResource(extruding: square), try MeshResource(extruding: AttributedString("A"))] }
        let made = try now()
        let letter = try await MeshResource(extruding: AttributedString("A"))
        #expect(made[0].bounds == mesh.bounds && made[1].bounds == letter.bounds)
        #expect(mesh.bounds == BoundingBox(min: [0, 0, -0.125], max: [1, 1, 0.125]))
        #expect(mesh.contents.models.first?.parts.map(\.id) == ["Pre-Inset Shape (Front)", "Pre-Inset Shape (Back)", "Shape Extrusion"])
        #expect(abs(volume(mesh) - 0.25) < 1e-5 && facesOut(mesh))
        var options = MeshResource.ShapeExtrusionOptions()
        options.chamferRadius = 0.05
        options.materialAssignment = .init(front: 0, back: 1, extrusion: 2, frontChamfer: 3, backChamfer: 4)
        mesh = try await MeshResource(extruding: square, extrusionOptions: options)
        #expect(abs(mesh.bounds.max.z - 0.175) < 1e-6 && abs(mesh.bounds.min.z + 0.175) < 1e-6 && mesh.expectedMaterialCount == 5)
        #expect(facesOut(mesh) && volume(mesh) > 0.33 && volume(mesh) < 0.35)
        let front = try #require(mesh.contents.models.first?.parts.first { $0.id == "Post-Inset Shape (Front)" })
        #expect(front.positions.elements.map(\.x).min().map { abs($0 - 0.05) < 1e-6 } == true)
        options.chamferMode = .front
        mesh = try await MeshResource(extruding: square, extrusionOptions: options)
        #expect(abs(mesh.bounds.min.z + 0.125) < 1e-6 && abs(mesh.bounds.max.z - 0.175) < 1e-6)
        var profile = ShapePath()
        profile.move(to: .zero)
        profile.addLine(to: CGPoint(x: 0.5, y: 0.2))
        options.chamferProfile = profile
        await #expect(throws: ShapeExtrusionError.self) { try await MeshResource(extruding: square, extrusionOptions: options) }
    }

    @Test("A hole goes through, and curves have the lines asked for")
    func holes() async throws {
        var ring = square
        ring.addEllipse(in: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        let mesh = try await MeshResource(extruding: ring)
        let hole = 0.25 * 24 / 2 * 0.0625 * sin(Float.pi / 12)
        #expect(abs(volume(mesh) - (0.25 - hole)) < 1e-3 && facesOut(mesh))
        let disc = try await MeshResource(extruding: ShapePath(ellipseIn: CGRect(x: 0, y: 0, width: 1, height: 1)))
        #expect(disc.contents.models.first?.parts.first?.positions.count == 24)
        #expect(try await MeshResource(extruding: ShapePath()).expectedMaterialCount == 0)
    }

    @Test("A shape follows a line, turning with it, and goes through transforms")
    func traces() async throws {
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .tracePositions([[0, 0, 0], [0, 0, 1], [1, 0, 2]])
        var mesh = try await MeshResource(extruding: square, extrusionOptions: options)
        #expect((mesh.bounds.max - SIMD3(1.7071068, 1, 2)).length < 1e-4 && mesh.bounds.min.length < 1e-4)
        options.extrusionMethod = .traceTransforms([.identity, Transform(scale: [2, 1, 1], translation: [0, 0, 2]).matrix])
        mesh = try await MeshResource(extruding: square, extrusionOptions: options)
        #expect((mesh.bounds.max - SIMD3(2, 1, 2)).length < 1e-5 && abs(volume(mesh) - 3) < 1e-4)
    }

    @Test("Text's 72 points to a metre, as RealityKit has it")
    func text() async throws {
        let mesh = try await MeshResource(extruding: AttributedString("Hi"))
        #expect(abs(mesh.bounds.max.z - 0.125 / 72) < 1e-6)
        #expect(mesh.bounds.extents.y > 0.1 && mesh.bounds.extents.y < 0.14)
    }

    @Test("A text panel has its colour and its text in front")
    func panel() throws {
        var text = TextComponent()
        #expect(text.size == .zero && text.cornerRadius == 0 && text.backgroundColor == nil && text.text == nil)
        #expect(text.makeModel() == nil)
        text.text = AttributedString("Hello")
        text.size = CGSize(width: 144, height: 72)
        #expect(text.makeModel()?.materials.count == 1)
        text.backgroundColor = RealityColor.red.asParameter
        let model = try #require(text.makeModel())
        #expect(model.materials.count == 2)
        #expect((model.mesh.bounds.min - SIMD3(-1, -0.5, 0)).length < 1e-5 && abs(model.mesh.bounds.max.z - 0.001) < 1e-6)
    }

    @Test("Collision shapes are drawn as they are")
    func shapes() async throws {
        let box = await MeshResource(shape: .generateBox(size: [1, 2, 3]).offsetBy(translation: [2, 0, 0]))
        #expect(box.bounds == BoundingBox(min: [1.5, -1, -1.5], max: [2.5, 1, 1.5]))
        let tall = await MeshResource(shape: .generateCapsule(height: 2, radius: 0.5))
        #expect((tall.bounds.max - SIMD3(0.5, 1, 0.5)).length < 1e-4)
        let corners = (0..<8).map { SIMD3<Float>(Float($0 & 1), Float($0 >> 1 & 1), Float($0 >> 2 & 1)) }
        let cube = try await MeshResource(shape: ShapeResource.generateConvex(from: corners + [[0.5, 0.5, 0.5], [0.2, 0.7, 0]]))
        #expect(abs(volume(cube) - 1) < 1e-5)
        let ball = (0..<60).map { i -> SIMD3<Float> in
            let z = 1 - (2 * Float(i) + 1) / 60, r = (1 - z * z).squareRoot(), a = Float(i) * 2.399963
            return [r * cos(a), r * sin(a), z]
        }
        let round = try await MeshResource(shape: ShapeResource.generateConvex(from: ball))
        // Every point's on the hull: 2n - 4 triangles.
        #expect(round.mesh.vertexCount == 3 * 116 && volume(round) > 3.5 && volume(round) < 4.19)
    }

    @Test("A trigger volume's a trigger, whatever it meets")
    func triggers() {
        #expect(TriggerVolume().components[CollisionComponent.self] == nil)
        let volume = TriggerVolume(shape: .generateSphere(radius: 1))
        #expect(volume.components[CollisionComponent.self]?.mode == .trigger && volume.components[CollisionComponent.self]?.filter == .sensor)
    }
}

@Suite("Lightmaps and video")
@MainActor
struct LightmapTests {

    private func image(_ pixel: [UInt8]) -> TextureResource {
        TextureResource(image: ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: pixel), semantic: .raw)
    }

    @Test("A resource says what it has, and refuses what it hasn't")
    func resource() throws {
        let bake = LightmapResource.BakeDescriptor.ambientOcclusion(.init(sourceAtlasReference: .init()))
        let entity = try LightmapResource.EntityLightmapDescriptor(perPartData: [.init(bakeDescriptor: bake)])
        let resource = try LightmapResource(atlasTextures: [image([255, 0, 0, 255])], perEntityData: [entity])
        #expect(resource.bakeTypes == [.ambientOcclusion] && resource.entityCount == 1)
        #expect(throws: RealityKitError.self) { try LightmapResource(atlasTextures: [], perEntityData: [entity]) }
        #expect(LightmapComponent(resource: resource).indirectIrradianceContributionScale == 1)
    }

    @Test("A baked colour's drawn as it is, by the entity's own light or an ancestor's", .enabled("Needs a display") {
        try await MainActor.run { do { try SDL.initialize(subSystems: [.video]); return true } catch { return false } }
    })
    func drawing() throws {
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 32, height: 32), backend: backend)
        view.mapsTones = false
        view.environment.background = .color(.blue)
        view.environment.lighting.resource = darkness
        let bake = LightmapResource.BakeDescriptor.finalShadedColor(.init(sourceAtlasReference: .init()))
        let resource = try LightmapResource(atlasTextures: [image([0, 255, 0, 255])], perEntityData: [.init(perPartData: [.init(bakeDescriptor: bake)])])
        let anchor = AnchorEntity(world: [0, 0, -3])
        let box = ModelEntity(mesh: .generateBox(size: 2), materials: [SimpleMaterial(color: .red, isMetallic: false)])
        anchor.addChild(box)
        view.scene.addAnchor(anchor)
        func middle() throws -> [UInt8] {
            let drawn = try #require(view.renderFrame(atTime: 0)), start = 16 * drawn.bytesPerRow + 16 * 4
            for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
            return Array(drawn.pixels[start..<start + 3])
        }
        #expect(try middle() != [0, 255, 0])
        var lightmap = LightmapComponent(resource: resource)
        lightmap.entityIndexInLightmapResource = [box: 0]
        anchor.components.set(lightmap)
        #expect(try middle() == [0, 255, 0])
        lightmap.entityIndexInLightmapResource = [anchor: 0]
        anchor.components.set(lightmap)
        #expect(try middle() != [0, 255, 0])
        // Light that bounces adds to the surface, by how much it's asked to.
        let red = try middle()[0]
        let indirect = LightmapResource.BakeDescriptor.indirectDiffuseIrradiance(.init(sourceAtlasReference: .init()))
        lightmap = LightmapComponent(resource: try LightmapResource(atlasTextures: [image([255, 255, 255, 255])],
                                                                    perEntityData: [.init(perPartData: [.init(bakeDescriptor: indirect)])]))
        lightmap.indirectIrradianceContributionScale = 3
        anchor.components.remove(LightmapComponent.self)
        box.components.set(lightmap)
        #expect(try middle()[0] > red)
    }

    #if canImport(AVFoundation)
    @Test("A video's black before its first frame, and its screen's shape is its frames'")
    func video() throws {
        let player = AVPlayer(), material = VideoMaterial(avPlayer: player)
        #expect(material.avPlayer === player && material.controller.currentImageSize == nil && material.descriptor.diffuse.color == SIMD4(0, 0, 0, 1))
        let component = VideoPlayerComponent(avPlayer: player)
        #expect(component.playerScreenSize == .zero && component.model(of: Entity()) == nil && component.viewingMode == nil && component.currentRenderingStatus == .loading)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 4, 2, kCVPixelFormatType_32BGRA, nil, &buffer)
        let made = try #require(buffer)
        CVPixelBufferLockBaseAddress(made, [])
        CVPixelBufferGetBaseAddress(made)?.storeBytes(of: 0xFF10_2030, as: UInt32.self)
        CVPixelBufferUnlockBaseAddress(made, [])
        let image = try #require(VideoSource.read(made))
        #expect(image.width == 4 && image.height == 2 && Array(image.pixels[0..<4]) == [0x30, 0x20, 0x10, 0xFF])
    }
    #endif

    @Test("Spaces convert between each other, and boxes measure")
    func spaces() {
        let a = Entity(), b = Entity()
        a.position = [1, 0, 0]
        a.addChild(b)
        b.position = [0, 2, 0]
        #expect(b.convert(SIMD3<Float>.zero, from: .scene) == [-1, -2, 0])
        #expect(SceneRealityCoordinateSpace().convert(SIMD3<Float>(0, 0, 1), from: b) == [1, 2, 1])
        var box = BoundingBox(min: [-1, -1, -1], max: [1, 1, 1])
        #expect(box.distanceSquared(toPoint: [3, 0, 0]) == 4 && box.distanceSquared(toPoint: .zero) == 0 && BoundingBox().isEmpty)
        box.transform(by: Transform(translation: [1, 0, 0]).matrix)
        #expect(box.max == [2, 1, 1])
    }
}

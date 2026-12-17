import Foundation
import SceneCore
import SceneSDL
import SDL3Swift
import Testing
@testable import SceneReality

/// A square facing +z that gives off so much light.
@MainActor
func glowing(_ light: Float, size: Float = 1) -> ModelEntity {
    var material = UnlitMaterial()
    var bytes = [UInt8]()
    for _ in 0..<4 { withUnsafeBytes(of: SIMD4<Float>(light, light, light, 1)) { bytes += $0 } }
    let image = ImageBuffer(width: 2, height: 2, format: .rgba32Float, pixels: bytes)
    material.color = .init(tint: .white, texture: .init(try! TextureResource(image: image, options: .init(semantic: .hdrColor))))
    return ModelEntity(mesh: .generatePlane(width: size, height: size), materials: [material])
}

/// What's done to a frame's light before it's shown, decals, light probes and the layers of a surface, against values that
/// RealityKit's renderer gave.
@MainActor
@Suite("Finishing frames")
struct FinishTests {

    @Test("The default curve fits light as RealityKit's does, and can be undone")
    func curve() {
        let pieces = ToneMappingComponent().curve.pieces
        for (light, shown) in [(0.01, 0.0033), (0.05, 0.0281), (0.18, 0.1293), (0.5, 0.3721), (1, 0.666), (1.5, 0.8672), (2, 0.9971), (4, 1.1621), (8, 1.168)] as [(Float, Float)] {
            #expect(abs(pieces.apply(light) - shown) < 0.004, "\(light) gives \(pieces.apply(light)), not \(shown)")
            if light < 2 { #expect(abs(pieces.undo(pieces.apply(light)) - light) < 0.01 * max(light, 0.2)) }
        }
        var toe = ToneMappingComponent()
        toe.toeStrength = 0.8
        #expect(abs(toe.curve.pieces.apply(0.05) - 0.0049) < 0.003 && abs(toe.curve.pieces.apply(1) - 0.6489) < 0.006)
    }

    @Test("Components anywhere in a scene say how its frames are finished")
    func components() throws {
        let scene = Scene(), anchor = AnchorEntity(), child = Entity()
        anchor.addChild(child)
        scene.addAnchor(anchor)
        func finish(_ change: (inout RealityFrameEncoder) -> Void = { _ in }) -> FrameFinish? {
            var encoder = RealityFrameEncoder(scene: scene, environment: .init(), time: 0)
            change(&encoder)
            return encoder.finish()
        }
        #expect(finish() == FrameFinish(toneCurve: ToneCurve()))
        #expect(finish { $0.mapsTones = false } == FrameFinish())
        var curve = ToneMappingComponent()
        curve.exposure = 2
        child.components.set(curve)
        #expect(finish()?.toneCurve?.exposure == 2)
        child.components.set(BloomComponent(scope: .hierarchical))
        #expect(finish()?.bloom == FrameFinish.Bloom(strength: 0.25, threshold: 1, radius: 6, isScoped: true))
        anchor.components.set(BloomComponent(scope: .unbounded))
        var options = BloomOptionsComponent()
        options.strength = 0.5
        anchor.components.set(options)
        #expect(finish()?.bloom == FrameFinish.Bloom(strength: 0.5, threshold: 1, radius: 6, isScoped: false))
        child.isEnabled = false
        #expect(finish()?.toneCurve?.exposure == 0)
    }

    @available(macOS 26, iOS 26, tvOS 26, visionOS 26, *)
    @Test("Probes light what's among them by how near each is, and nothing outside them")
    func probes() throws {
        let one = InlineArray<3, SIMD4<Float>>(repeating: SIMD4(1, 0, 0, 0)), two = InlineArray<3, SIMD4<Float>>(repeating: SIMD4(2, 0.5, 0, 0))
        let resource = try DiffuseProbeResource(positions: [[-2, -2, -2], [2, -2, -2], [0, 2, -2], [0, 0, 2]], coefficients: [one, two, one, one],
                                                tetrahedronIndices: [SIMD4(0, 1, 2, 3)])
        #expect(near(try #require(resource.light(at: [2, -2, -2])).constant, SIMD3(repeating: 2)))
        #expect(near(try #require(resource.light(at: [-2, -2, -2])).constant, SIMD3(repeating: 1)))
        let middle = try #require(resource.light(at: [0, -0.5, -1]))
        #expect(near(middle.constant, SIMD3(repeating: 1.25)) && near(middle.x, SIMD3(repeating: 0.125)))
        #expect(resource.light(at: [5, 0, 0]) == nil)
    }

    @Test("A decal's laid over lit surfaces in its box only, the first of the same order on top")
    func decalDraws() throws {
        let decal = Entity(), floor = ModelEntity(mesh: .generatePlane(width: 3, height: 3), materials: [SimpleMaterial()])
        var component = PhysicallyBasedDecalComponent(baseColor: .init(tint: .red))
        component.bounds = SIMD3(0.4, 0.2, 0.4)
        let call = DrawCall(meshKey: nil, mesh: floor.model!.mesh.mesh, submeshIndex: 0, material: SimpleMaterial().descriptor, worldTransform: .identity, opacity: 1)
        decal.position.z = 0.1
        let laid = try #require(component.laid(over: call, at: decal.worldMatrix))
        #expect(laid.material.alphaMode == .blend && !laid.material.writesToDepthBuffer && !laid.castsShadow && laid.clip?.planes.count == 6)
        let projection = try #require(laid.projection)
        #expect(projection.transformPoint(SIMD3(-0.2, 0.1, 0)).x == 0 && abs(projection.transformPoint(SIMD3(-0.2, 0.1, 0)).y) < 1e-6)
        #expect(component.laid(over: call, at: Matrix4x4(translation: SIMD3(0, 0, -0.1))) == nil, "the floor's behind it")
        #expect(component.laid(over: call, at: Matrix4x4(translation: SIMD3(0, 0, 0.5))) == nil, "it doesn't reach the floor")
        var unlit = call
        unlit.material.lightingModel = .unlit
        #expect(component.laid(over: unlit, at: decal.worldMatrix) == nil)
        component.baseColor = nil
        component.metallic = 1.0
        #expect(component.laid(over: call, at: decal.worldMatrix) == nil)
        component.emissive = .init(color: .white)
        #expect(component.laid(over: call, at: decal.worldMatrix)?.material.blendMode == .add)
    }

    @Suite(.serialized, .enabled("Needs a display") { try await hasVideo() })
    @MainActor
    struct Drawing {

        /// What every picture here is drawn with: there are many, and few contexts to be had.
        @MainActor private static var shared: SDLOffscreenRenderBackend?

        /// The light in a picture 128 across of a metre and a quarter, seen along -z with no light but what's given.
        private func render(_ entities: [Entity], mapsTones: Bool = false, environment: EnvironmentResource? = nil) throws -> (Int, Int) -> SIMD3<Float> {
            let scene = Scene(), anchor = AnchorEntity(), camera = Entity()
            var lens = OrthographicCameraComponent()
            lens.scale = 0.5
            camera.components.set(lens)
            camera.position.z = 2
            for entity in [camera] + entities { anchor.addChild(entity) }
            scene.addAnchor(anchor)
            var surroundings = ARView.Environment()
            surroundings.background = .color(.black)
            surroundings.lighting.resource = environment
            // So little that it's none: a renderer that keeps light in 32 bits shows what's left of 2⁻³⁰.
            if environment == nil { surroundings.lighting.intensityExponent = -200 }
            var encoder = RealityFrameEncoder(scene: scene, environment: surroundings, time: 0)
            encoder.mapsTones = mapsTones
            let backend = try Self.shared ?? SDLOffscreenRenderBackend(profile: .core)
            Self.shared = backend
            var target = RenderTargetDescriptor(width: 128, height: 128, clearColor: SIMD4(0, 0, 0, 1), sampleCount: 4)
            target.finish = FrameFinish(keepsLight: true)
            let image = try FrameDrawer(backend).image(encoder, target)
            try #require(image.format == .rgba32Float)
            return { x, y in
                image.pixels.withUnsafeBytes { bytes in
                    func channel(_ i: Int) -> Float { bytes.loadUnaligned(fromByteOffset: y * image.bytesPerRow + x * 16 + i * 4, as: Float.self) }
                    return SIMD3(channel(0), channel(1), channel(2))
                }
            }
        }

        private func evenLight() throws -> EnvironmentResource {
            try EnvironmentResource(equirectangular: ImageBuffer(width: 4, height: 2, format: .rgba8, pixels: [UInt8](repeating: 255, count: 32)))
        }

        private func matte(_ color: SceneReality.Material.Color, _ change: (inout PhysicallyBasedMaterial) -> Void = { _ in }) -> PhysicallyBasedMaterial {
            var material = PhysicallyBasedMaterial()
            material.baseColor.tint = color
            material.roughness = 1.0
            material.metallic = 0.0
            change(&material)
            return material
        }

        @Test("Light brighter than shows is kept until its tones are mapped, and a material can be shown as it is")
        func tones() throws {
            let bare = try render([glowing(4)])(64, 64)
            #expect(near(bare, SIMD3(repeating: 4), 0.02), "\(bare)")
            #expect(near(try render([glowing(4)], mapsTones: true)(64, 64), SIMD3(repeating: 1.1621), 0.01))
            let plain = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [UnlitMaterial(color: .white)])
            #expect(near(try render([plain], mapsTones: true)(64, 64), SIMD3(repeating: 0.666), 0.005))
            plain.model?.materials = [UnlitMaterial(color: .white, applyPostProcessToneMap: false)]
            #expect(near(try render([plain], mapsTones: true)(64, 64), SIMD3(repeating: 1), 0.01))
        }

        @Test("What's bright glows about it, by how far and how much, and only what's in a hierarchy that does")
        func bloom() throws {
            func lit(_ light: Float, _ scope: BloomComponent.BloomScope?, onParent: Bool = false) throws -> (Float, Float) {
                let square = glowing(light, size: 0.125), parent = Entity(), other = glowing(light, size: 0.125)
                parent.addChild(square)
                other.position.x = -0.35
                if let scope { (onParent ? parent : square).components.set(BloomComponent(scope: scope)) }
                let pixel = try render([parent, other])
                return (pixel(64 + 10, 64).x, pixel(19 - 10, 64).x)
            }
            let none = try lit(4, nil), all = try lit(4, .unbounded), one = try lit(4, .hierarchical), above = try lit(4, .hierarchical, onParent: true)
            #expect(none.0 == 0 && none.1 == 0)
            #expect(all.0 > 0.1 && abs(all.0 - all.1) < 0.2, "\(all)")
            #expect(one.0 > 0.1 && one.1 < 0.01, "\(one)")
            #expect(abs(above.0 - one.0) < 1e-3)
            #expect(try lit(0.9, .unbounded).0 == 0, "below the threshold")
        }

        @Test("A decal colours the floor in its box, its image the right way up, under glass but not on unlit surfaces")
        func decals() throws {
            let floor = ModelEntity(mesh: .generatePlane(width: 3, height: 3), materials: [matte(.gray)])
            func decal(_ component: PhysicallyBasedDecalComponent) -> Entity {
                let entity = Entity()
                entity.position.z = 0.1
                entity.components.set(component)
                return entity
            }
            var red = PhysicallyBasedDecalComponent(baseColor: .init(tint: .red)), blue = PhysicallyBasedDecalComponent(baseColor: .init(tint: .blue))
            red.bounds = SIMD3(0.4, 0.2, 0.4)
            blue.bounds = SIMD3(0.2, 0.2, 0.4)
            var pixel = try render([floor, decal(red), decal(blue)], environment: evenLight())
            #expect(pixel(64, 64).x > 0.9 && pixel(64, 64).z < 0.1, "the first is on top: \(pixel(64, 64))")
            #expect(pixel(64 + 22, 64).x > 0.9 && near(pixel(64 + 27, 64), pixel(5, 5), 1e-3) && near(pixel(64, 64 + 14), pixel(5, 5), 1e-3), "\(pixel(64 + 22, 64)) \(pixel(64 + 27, 64)) \(pixel(64, 64 + 14)) \(pixel(5, 5))")
            blue.sortOrder = 1
            pixel = try render([floor, decal(red), decal(blue)], environment: evenLight())
            #expect(pixel(64, 64).z > 0.9 && pixel(64, 64).x < 0.1 && pixel(64 + 20, 64).x > 0.9)

            let picture = ImageBuffer(width: 2, height: 2, format: .rgba8, pixels: [0, 0, 255, 255, 255, 255, 255, 0, 255, 0, 0, 255, 0, 255, 0, 255])
            var image = PhysicallyBasedDecalComponent(baseColor: .init(tint: .white, texture: .init(try TextureResource(image: picture, options: .init(semantic: .color)))))
            image.bounds = SIMD3(0.4, 0.4, 0.4)
            pixel = try render([floor, decal(image)], environment: evenLight())
            #expect(pixel(45, 45).z > 0.8 && pixel(45, 45).x < 0.1, "\(pixel(45, 45))")
            #expect(pixel(45, 83).x > 0.8 && pixel(83, 83).y > 0.8 && near(pixel(83, 45), pixel(5, 5), 0.02))

            floor.model?.materials = [UnlitMaterial(color: .gray)]
            pixel = try render([floor, decal(red)], environment: evenLight())
            #expect(near(pixel(64, 64), pixel(5, 5), 1e-4))
        }

        @Test("Surfaces lit from all around are as bright as RealityKit's")
        func surfaces() throws {
            let ball = ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.init(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))])
            func light(_ change: (inout PhysicallyBasedMaterial) -> Void = { _ in }) throws -> [Float] {
                ball.model?.materials = [matte(.init(red: 0.5, green: 0.5, blue: 0.5, alpha: 1), change)]
                let pixel = try render([ball], environment: evenLight())
                return [pixel(64, 64).x, pixel(64 + 37, 64).x]
            }
            func alike(_ a: [Float], _ b: [Float], _ far: Float = 0.03) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < far } }
            #expect(alike(try light(), [0.1807, 0.1884]))
            #expect(alike(try light { $0.specular = 0.0 }, [0.1722, 0.173]))
            #expect(alike(try light { $0.roughness = 0.0 }, [0.2454, 0.2598]))
            let sheen = try light {
                $0.sheen = .init(tint: .white)
                $0.baseColor.tint = .black
                $0.specular = 0.0
                $0.roughness = 0.5
            }
            #expect(alike(sheen, [0.1162, 0.247]), "\(sheen)")
        }

        @available(macOS 26, iOS 26, tvOS 26, visionOS 26, *)
        @Test("Light probes light a surface by the way it faces, as bright as RealityKit's")
        func probes() throws {
            let white = ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.white) { $0.specular = 0.0 }]), group = Entity()
            let coefficients: InlineArray<3, SIMD4<Float>> = [SIMD4(1, 0.5, 0, 0), SIMD4(1, 0, 0.5, 0), SIMD4(1, 0, 0, 0.5)]
            group.components.set(DiffuseLightProbeGroupComponent(resource: try DiffuseProbeResource(
                positions: [[-2, -2, -2], [2, -2, -2], [0, 2, -2], [0, 0, 2]], coefficients: [coefficients, coefficients, coefficients, coefficients],
                tetrahedronIndices: [SIMD4(0, 1, 2, 3)])))
            white.components.set(DiffuseLightProbeReceiverComponent(probeGroup: group))
            let pixel = try render([group, white])
            #expect(near(pixel(64, 64), SIMD3(0.3459, 0.3442, 0.5186), 0.03), "\(pixel(64, 64))")
        }

        @Test("Anisotropy stretches a highlight along a surface's texture, or across it with the angle turned")
        func anisotropy() throws {
            let sun = DirectionalLight()
            sun.light.intensity = 1000
            func highlight(_ level: Float, _ angle: Float) throws -> (across: Float, up: Float) {
                let ball = ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.white) {
                    ($0.metallic, $0.roughness, $0.anisotropyLevel, $0.anisotropyAngle) = (1.0, 0.4, .init(floatLiteral: level), .init(floatLiteral: angle))
                }])
                let pixel = try render([ball, sun])
                return (pixel(64 + 15, 64).x, pixel(64, 64 - 15).x)
            }
            let even = try highlight(0, 0), along = try highlight(0.5, 0), turned = try highlight(0.5, 0.25)
            #expect(abs(even.across - even.up) < 0.3 * even.across, "\(even)")
            #expect(along.across > even.across * 1.3 && along.up < even.up * 0.7, "\(along) \(even)")
            #expect(turned.up > even.up * 1.3 && turned.across < even.across * 0.7, "\(turned)")
        }

        @Test("Matte surfaces give back light from the side as RealityKit's do, smooth and rough")
        func matteLight() throws {
            let sun = DirectionalLight()
            sun.light.intensity = 1000
            func across(_ roughness: Float, _ angle: Float) throws -> [Float] {
                sun.look(at: .zero, from: SIMD3(sin(angle * .pi / 180), 0, cos(angle * .pi / 180)), relativeTo: nil)
                let pixel = try render([ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.white) {
                    $0.specular = 0.0
                    $0.roughness = .init(floatLiteral: roughness)
                }]), sun])
                return [-0.5578, -0.2766, 0.0047, 0.2859, 0.5672].map { place in
                    let x = 63.5 + Float(place) * 0.4 * 128, left = Int(x.rounded(.down)), part = x - Float(left)
                    return pixel(left, 64).x * (1 - part) + pixel(left + 1, 64).x * part
                }
            }
            for (roughness, angle, expected) in [
                (0, 0, [0.4051, 0.4703, 0.4894, 0.4699, 0.4043]),
                (0, 60, [0.0000, 0.0862, 0.2371, 0.3541, 0.4402]),
                (0, 90, [0.0000, 0.0000, 0.0000, 0.1118, 0.2713]),
                (0.5, 0, [0.4168, 0.4781, 0.4965, 0.4781, 0.4160]),
                (0.5, 60, [0.0000, 0.0965, 0.2406, 0.3523, 0.4371]),
                (0.5, 90, [0.0000, 0.0000, 0.0001, 0.1131, 0.2596]),
                (1, 0, [0.4543, 0.5039, 0.5195, 0.5039, 0.4531]),
                (1, 60, [0.0000, 0.1283, 0.2504, 0.3484, 0.4273]),
                (1, 90, [0.0000, 0.0000, 0.0003, 0.1168, 0.2231]),
            ] as [(Float, Float, [Float])] {
                let shown = try across(roughness, angle)
                for (a, b) in zip(shown, expected) { #expect(abs(a - b) < 0.012, "\(roughness) at \(angle)°: \(shown), not \(expected)") }
            }
        }

        @Test("A polished metal's highlight is as bright and as wide as RealityKit's, light moved 0°, 1° and 4° aside")
        func polish() async throws {
            let expected: [(Float, [Float])] = [(0.05, [537.5, 22.42, 0.31]), (0.075, [954.69, 87.4, 1.54]), (0.1, [684.38, 155.37, 4.46]),
                                                (0.15, [204.69, 127.54, 14.44]), (0.2, [70.17, 59.28, 19.23])]
            for (roughness, values) in expected {
                await Task.yield()
                for (value, aside) in zip(values, [0, 1, 4] as [Float]) {
                    let sun = DirectionalLight(), angle = aside * .pi / 180
                    // What's brighter than the picture holds is measured by a dimmer light.
                    let dimming = max(1, value * 2)
                    sun.light.intensity = 1000 / dimming
                    sun.look(at: .zero, from: SIMD3(sin(angle), 0, cos(angle)), relativeTo: nil)
                    // All of it in the picture: Apple's software renderer, which a Mac without a GPU draws with, leaves out
                    // some turned triangles that reach far beyond it.
                    let plane = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [matte(.white) {
                        ($0.metallic, $0.roughness) = (1.0, .init(floatLiteral: roughness))
                    }])
                    // RealityKit rounds normals to a byte, where nothing is 1/255.
                    plane.look(at: SIMD3(1, 1, -255), from: .zero, relativeTo: nil)
                    let shown = try render([plane, sun])(64, 64).x * dimming
                    #expect(abs(shown - value) < max(0.02, 0.05 * value), "\(roughness) rough, \(aside)° aside: \(shown), not \(value)")
                }
            }
        }

        private enum Surface { case metal, grayMetal, brushed, shiny, shinyWhite, matte, lacquer, lacqueredWhite, cloth, whiteCloth, metalCloth }
        /// Where a surface's light is: everywhere, where it reflects to the eye, straight out of it, or 60° to the side of that.
        private enum Lighting { case around, mirrored, faced, beside }

        @Test("Surfaces reflect what RealityKit's do, seen straight on and 55° and 75° away")
        func reflections() async throws {
            let expected: [(Surface, Float, Lighting, [Float])] = [
                (.metal, 0.3, .mirrored, [14.2578, 23.1875, 43.2188]),
                (.metal, 0.5, .faced, [1.8916, 0.2164, 0.1788]),
                (.metal, 0.75, .beside, [0.2061, 0.1700, 0.1599]),
                (.metal, 1.0, .faced, [0.4836, 0.4563, 0.4038]),
                (.metal, 1.0, .around, [0.9893, 0.9917, 0.9922]),
                (.grayMetal, 1.0, .around, [0.2693, 0.3076, 0.3667]),
                (.grayMetal, 0.5, .around, [0.4817, 0.4763, 0.5000]),
                (.shiny, 0.3, .around, [0.0795, 0.0928, 0.2285]),
                (.shiny, 0.5, .mirrored, [0.1495, 0.2539, 1.1816]),
                (.shiny, 0.75, .around, [0.0547, 0.0610, 0.0862]),
                (.shinyWhite, 0.5, .around, [1.0215, 1.0225, 0.9512]),
                (.shinyWhite, 0.5, .beside, [0.2272, 0.2227, 0.1915]),
                (.shinyWhite, 1.0, .around, [1.0576, 1.0693, 1.1260]),
                (.matte, 0.1, .around, [1.0010, 0.9878, 0.7905]),
                (.matte, 1.0, .around, [1.0859, 1.0879, 1.1270]),
                (.matte, 0.5, .beside, [0.2384, 0.2368, 0.2028]),
                (.lacquer, 0.5, .around, [0.0368, 0.0475, 0.1086]),
                (.lacquer, 0.5, .faced, [0.0746, 0.0068, 0.0050]),
                (.lacqueredWhite, 0.5, .around, [1.0830, 1.0840, 1.1133]),
                (.lacqueredWhite, 0.5, .mirrored, [0.5732, 0.3357, 1.1016]),
                (.cloth, 0.3, .around, [0.0107, 0.1080, 0.4543]),
                (.cloth, 0.5, .beside, [0.0111, 0.0673, 0.1532]),
                (.whiteCloth, 0.5, .around, [0.2058, 0.4043, 0.6650]),
                (.whiteCloth, 1.0, .faced, [0.1707, 0.2498, 0.2756]),
                (.metalCloth, 0.5, .around, [0.1162, 0.3145, 0.5752]),
                (.brushed, 0.5, .mirrored, [1.0693, 1.6914, 3.0859]),
                (.brushed, 1.0, .faced, [0.0669, 0.0897, 0.1210]),
                (.brushed, 1.0, .mirrored, [0.0669, 0.0538, 0.0603]),
                (.brushed, 0.5, .beside, [0.0093, 0.0086, 0.0109]),
            ]
            let light = try evenLight()
            let gray = SceneReality.Material.Color(red: 0.73536, green: 0.73536, blue: 0.73536, alpha: 1)
            for (surface, roughness, lighting, values) in expected {
                // Others have the main actor between these.
                await Task.yield()
                var shown: [Float] = []
                for tilt in [0, 55, 75] as [Float] {
                    let angle = tilt * .pi / 180, out = SIMD3<Float>(sin(angle), 0, cos(angle)), sun = DirectionalLight()
                    let plane = ModelEntity(mesh: .generatePlane(width: 4, height: 4), materials: [matte(.white) {
                        $0.roughness = .init(floatLiteral: roughness)
                        $0.specular = [.shiny, .shinyWhite].contains(surface) ? 1.0 : 0.0
                        $0.metallic = [.metal, .grayMetal, .brushed, .metalCloth].contains(surface) ? 1.0 : 0.0
                        if [.shiny, .lacquer, .cloth].contains(surface) { $0.baseColor.tint = .black }
                        if [.grayMetal, .brushed].contains(surface) { $0.baseColor.tint = gray }
                        if surface == .brushed { $0.anisotropyLevel = 0.6 }
                        if [.cloth, .whiteCloth, .metalCloth].contains(surface) { $0.sheen = .init(tint: .white) }
                        if [.lacquer, .lacqueredWhite].contains(surface) {
                            ($0.clearcoat, $0.clearcoatRoughness, $0.roughness) = (1.0, .init(floatLiteral: roughness), 1.0)
                        }
                    }])
                    plane.orientation = Quaternion(angle: angle, around: SIMD3(0, 1, 0))
                    sun.light.intensity = 1000
                    let from = switch lighting {
                    case .around, .faced: out
                    case .mirrored: SIMD3<Float>(sin(2 * angle), 0, cos(2 * angle))
                    case .beside: out * 0.5 + SIMD3(0, Float(0.75).squareRoot(), 0)
                    }
                    sun.look(at: .zero, from: from, relativeTo: nil)
                    shown.append(try lighting == .around ? render([plane], environment: light)(64, 64).x : render([plane, sun])(64, 64).x)
                }
                for (a, b) in zip(shown, values) {
                    #expect(abs(a - b) < max(0.015, 0.12 * b), "\(surface), \(roughness) rough, \(lighting): \(shown), not \(values)")
                }
            }
        }

        /// A texture of one value for what isn't a color.
        private func value(_ red: Float, _ green: Float, _ blue: Float) throws -> PhysicallyBasedMaterial.Texture {
            var bytes = [UInt8]()
            for _ in 0..<4 { withUnsafeBytes(of: SIMD4<Float>(red, green, blue, 1)) { bytes += $0 } }
            return .init(try TextureResource(image: ImageBuffer(width: 2, height: 2, format: .rgba32Float, pixels: bytes), options: .init(semantic: .raw)))
        }

        private func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> RealityCGColor {
            #if canImport(CoreGraphics)
            CGColor(colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, components: [red, green, blue, 1])!
            #else
            func shown(_ light: CGFloat) -> Float { Float(light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055) }
            return RealityCGColor(red: shown(red), green: shown(green), blue: shown(blue))
            #endif
        }

        @Test("Light under a surface comes out beside where it went in, as far as RealityKit's does, with each texture")
        func subsurface() throws {
            let sun = DirectionalLight(), half = try value(0.5, 0.5, 0.5), quarter = try value(0.25, 0.25, 0.25)
            sun.light.intensity = 1000
            sun.look(at: .zero, from: SIMD3(1, 0, 0), relativeTo: nil)
            /// Along a ball lit from the right, from 0.84 of its radius on the dark side to as far on the lit.
            func across(_ change: (inout PhysicallyBasedMaterial) -> Void) throws -> [SIMD3<Float>] {
                let ball = ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.white) {
                    $0.specular = 0.0
                    $0.baseColor.tint = SceneReality.Material.Color(red: 0.90633, green: 0.73536, blue: 0.48453, alpha: 1)
                    $0.subsurfaceWeight = 1.0
                    $0.subsurfaceColor = .init(color: color(1, 0.5, 0.1))
                    $0.subsurfaceRadius = 0.3
                    change(&$0)
                }])
                let pixel = try render([ball, sun])
                // Between two pixels, where RealityKit was measured.
                return [-0.5578, -0.2766, 0.0047, 0.2859, 0.5672].map { place in
                    let x = 63.5 + Float(place) * 0.4 * 128, left = Int(x.rounded(.down)), part = x - Float(left)
                    return pixel(left, 64) * (1 - part) + pixel(left + 1, 64) * part
                }
            }
            let expected: [(String, (inout PhysicallyBasedMaterial) -> Void, [SIMD3<Float>])] = [
                ("as it is", { _ in }, [[0.0073, 0, 0], [0.0176, 0.0034, 0], [0.0331, 0.0148, 0.0027], [0.0823, 0.0482, 0.0184], [0.1289, 0.0844, 0.0343]]),
                ("radii by color", { $0.subsurfaceRadiusScale = .init(color: color(0.2, 1, 3)) },
                 [[0.0001, 0.0012, 0.0002], [0.0064, 0.0074, 0.0027], [0.0234, 0.0190, 0.0080], [0.0798, 0.0498, 0.0194], [0.1392, 0.0807, 0.0311]]),
                ("weight", { $0.subsurfaceWeight = .init(scale: 1, texture: half) },
                 [[0.0037, 0, 0], [0.0088, 0.0017, 0], [0.0167, 0.0075, 0.0014], [0.0802, 0.0479, 0.0185], [0.1387, 0.0871, 0.0345]]),
                ("color", { $0.subsurfaceColor.texture = quarter },
                 [[0, 0, 0], [0.0040, 0, 0], [0.0206, 0.0079, 0.0014], [0.0787, 0.0469, 0.0185], [0.1416, 0.0883, 0.0346]]),
                ("radius", { $0.subsurfaceRadius.texture = quarter },
                 [[0, 0, 0], [0.0040, 0, 0], [0.0206, 0.0079, 0.0014], [0.0787, 0.0469, 0.0185], [0.1416, 0.0883, 0.0346]]),
                ("radii by color's texture", { $0.subsurfaceRadiusScale = .init(color: color(1, 1, 1), texture: quarter) },
                 [[0, 0, 0], [0.0040, 0, 0], [0.0206, 0.0079, 0.0014], [0.0787, 0.0469, 0.0185], [0.1416, 0.0883, 0.0346]]),
                ("every texture at once", {
                    $0.subsurfaceWeight = .init(scale: 1, texture: half)
                    $0.subsurfaceColor.texture = half
                    $0.subsurfaceRadius.texture = half
                    $0.subsurfaceScatterAnisotropy.texture = half
                 }, [[0, 0, 0], [0.0020, 0, 0], [0.0103, 0.0040, 0.0007], [0.0785, 0.0472, 0.0185], [0.1452, 0.0891, 0.0347]]),
            ]
            for (name, change, values) in expected {
                let shown = try across(change)
                // RealityKit's own frames are of Display P3's light.
                let values = values.map { $0.x * SIMD3<Float>(1.22494, -0.04206, -0.01964) + $0.y * SIMD3(-0.22494, 1.04206, -0.07864) + $0.z * SIMD3(0, 0, 1.09827) }
                for (shown, value) in zip(shown, values.map { pointwiseMax($0, .zero) }) { #expect(near(shown, value, 0.004), "\(name): \(shown), not \(value)") }
            }
            // Light that goes on the way it came doesn't come out; light that turns back does more.
            let even = try across { _ in }, onward = try across { $0.subsurfaceScatterAnisotropy = 0.5 }, back = try across { $0.subsurfaceScatterAnisotropy = -0.5 }
            #expect(abs(onward[1].x - even[1].x / 2) < 0.001 && abs(back[1].x - even[1].x * 1.5) < 0.001)
            // Metal lets none in.
            #expect(try across { $0.metallic = 1.0 }[1] == .zero)
        }

        @Test("A bent normal takes light from around by where it's open, and keeps reflections of the rest away")
        func bentNormals() throws {
            var bytes = [UInt8]()
            for y in 0..<32 { for _ in 0..<64 { bytes += y < 16 ? [255, 255, 255, 255] : [0, 0, 0, 255] } }
            let sky = try EnvironmentResource(equirectangular: ImageBuffer(width: 64, height: 32, format: .rgba8, pixels: bytes))
            let up = try value(0.5, 1, 0.5), side = try value(1, 0.5, 0.5), quarter = try value(0.25, 0.25, 0.25)
            /// How bright a ball is in its middle, and 0.56 of its radius below and above.
            func shown(_ isMetal: Bool, _ bent: PhysicallyBasedMaterial.Texture?, occludes: Bool = false, occlusion: PhysicallyBasedMaterial.Texture? = nil) throws -> [Float] {
                let pixel = try render([ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.white) {
                    ($0.specular, $0.roughness) = (isMetal ? 1.0 : 0.0, 0.3)
                    $0.metallic = isMetal ? 1.0 : 0.0
                    $0.bentNormal = .init(texture: bent)
                    $0.enableSpecularOcclusion = occludes
                    $0.ambientOcclusion = .init(texture: occlusion)
                }])], environment: sky)
                return [64 + 29, 64, 64 - 29].map { pixel(64, $0).x }
            }
            let plain = try shown(false, nil), open = try shown(false, up)
            #expect(abs(plain[1] - 0.5) < 0.04 && plain[0] < 0.3 && plain[2] > 0.7, "\(plain)")
            #expect(open[0] > 0.8 && open[1] > 0.9 && open[2] > 0.8, "\(open)")
            #expect(abs(try shown(false, side)[2] - 0.5) < 0.04)
            let mirror = try shown(true, side), hidden = try shown(true, side, occludes: true)
            #expect(abs(mirror[2] - 0.99) < 0.05 && abs(hidden[2] - 0.5) < 0.06, "\(mirror) \(hidden)")
            let deep = try shown(true, up, occludes: true, occlusion: quarter)
            #expect(deep[2] < 0.06, "\(deep)")
            // Without its bent normal there's nothing to say what's hidden.
            #expect(try shown(true, nil, occludes: true) == shown(true, nil))
        }

        @Test("Anisotropy is scaled by its textures")
        func anisotropyTextures() throws {
            let sun = DirectionalLight()
            sun.light.intensity = 1000
            func highlight(_ level: PhysicallyBasedMaterial.AnisotropyLevel, _ angle: PhysicallyBasedMaterial.AnisotropyAngle, sheen: PhysicallyBasedMaterial.SheenColor? = nil) throws -> SIMD2<Float> {
                let ball = ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [matte(.white) {
                    ($0.metallic, $0.roughness, $0.anisotropyLevel, $0.anisotropyAngle) = (1.0, 0.4, level, angle)
                    $0.sheen = sheen
                }])
                let pixel = try render([ball, sun])
                return SIMD2(pixel(64 + 15, 64).x, pixel(64, 64 - 15).x)
            }
            let half = try value(0.5, 0.5, 0.5), plain = try highlight(0.5, 0.25), even = try highlight(0.0, 0.0)
            let level = try highlight(.init(scale: 1, texture: half), 0.25), both = try highlight(.init(scale: 1, texture: half), .init(scale: 0.5, texture: half))
            #expect(plain.y > even.y * 1.3)
            // With a texture where it'd be read if there were none: one that takes all of the sheen away.
            let beside = try highlight(.init(scale: 1, texture: half), 0.25, sheen: .init(tint: .white, texture: value(0, 0, 0)))
            #expect(pointwiseMax(beside - plain, plain - beside).max() < 0.002, "\(plain) \(beside)")
            #expect(pointwiseMax(level - plain, plain - level).max() < 0.002 && pointwiseMax(both - plain, plain - both).max() < 0.002, "\(plain) \(level) \(both)")
        }

        @Test("Lights give what RealityKit's do by their units, reach and cones")
        func lights() throws {
            func floor(_ light: Entity) throws -> (Int, Int) -> SIMD3<Float> {
                try render([ModelEntity(mesh: .generatePlane(width: 3, height: 3), materials: [matte(.white) { $0.specular = 0.0 }]), light])
            }
            let sun = DirectionalLight(), point = PointLight(), spot = SpotLight()
            sun.light.intensity = 1000
            let sunlit = try floor(sun)(64, 64).x
            #expect(abs(sunlit - 0.519) < 0.01, "\(sunlit)")
            point.light.intensity = 1000
            point.light.attenuationRadius = 10
            point.position.z = 1
            #expect(abs(try floor(point)(64, 64).x - 0.0413) < 0.004)
            spot.light = SpotLightComponent(color: .white, intensity: 1000, innerAngleInDegrees: 10, outerAngleInDegrees: 20, attenuationRadius: 10)
            spot.position.z = 1
            let pixel = try floor(spot)
            #expect(abs(pixel(64, 64).x - 0.1653) < 0.01, "\(pixel(64, 64).x)")
            // Its outer angle's the cone's whole width: 0.176 m from the middle a metre away.
            #expect(pixel(64 + 19, 64).x > 0 && pixel(64 + 25, 64).x == 0)
        }

        @Test("A spot light shines through its image as RealityKit's does")
        func projectedImages() throws {
            // Red says how far across it is, green how far down.
            let n = 128
            var values = [Float]()
            for y in 0..<n { for x in 0..<n { values += [(Float(x) + 0.5) / Float(n), (Float(y) + 0.5) / Float(n), 1, 1] } }
            let image = try TextureResource(image: ImageBuffer(width: n, height: n, format: .rgba32Float, pixels: values.withUnsafeBytes { Array($0) }),
                                            options: .init(semantic: .raw))
            func lit(_ place: SpotLightComponent.ProjectiveTexture.TextureCoordinateTransform?) throws -> (Int, Int) -> SIMD3<Float> {
                let spot = SpotLight()
                spot.light = SpotLightComponent(color: .white, intensity: 2000, innerAngleInDegrees: 50, outerAngleInDegrees: 60, attenuationRadius: 100)
                spot.position.z = 1
                if let place { spot.components.set(SpotLightComponent.ProjectiveTexture(texture: image, coordinateTransform: place)) }
                return try render([ModelEntity(mesh: .generatePlane(width: 3, height: 3), materials: [matte(.white) { $0.specular = 0.0 }]), spot])
            }
            let plain = try lit(nil)
            /// Where of the image is at a place of the wall.
            func read(_ place: SpotLightComponent.ProjectiveTexture.TextureCoordinateTransform, _ x: Float, _ y: Float) throws -> SIMD2<Float> {
                let at = (Int(64 + x * 128), Int(64 - y * 128)), through = try lit(place)(at.0, at.1), without = plain(at.0, at.1)
                return SIMD2(through.x / without.x, through.y / without.y)
            }
            func expect(_ place: SpotLightComponent.ProjectiveTexture.TextureCoordinateTransform, _ x: Float, _ y: Float, _ u: Float, _ v: Float) throws {
                let found = try read(place, x, y)
                #expect(abs(found.x - u) < 0.02 && abs(found.y - v) < 0.02, "\(found) at \(x), \(y), not \(u), \(v)")
            }
            // The cone's square is 2 tan 30° across, a metre away.
            try expect(.init(), 0.3, 0, 0.76, 0.5)
            try expect(.init(), 0, 0.3, 0.5, 0.24)
            try expect(.init(scale: [2, 2]), 0.3, 0, 0.63, 0.5)
            try expect(.init(offset: [0.25, 0]), -0.3, 0, 0.49, 0.5)
            #expect(try read(.init(offset: [0.25, 0]), 0.35, 0) == .zero)
            try expect(.init(rotation: 0.5), 0.3, 0, 0.728, 0.625)
            try expect(.init(offset: [0.2, 0.1], scale: [2, 1], rotation: 0.5), 0.3, 0, 0.814, 0.725)
        }

        @Test("Two hundred lights all light a surface, apart and together")
        func manyLights() throws {
            let wall = ModelEntity(mesh: .generatePlane(width: 2, height: 2), materials: [matte(.white) { $0.specular = 0.0 }])
            func spot(_ x: Float, _ y: Float, intensity: Float, angle: Float) -> SpotLight {
                let spot = SpotLight()
                spot.light = SpotLightComponent(color: .white, intensity: intensity, innerAngleInDegrees: angle * 0.8, outerAngleInDegrees: angle, attenuationRadius: 100)
                spot.position = [x, y, 1]
                return spot
            }
            // A spot each in 20 columns and 10 rows, each lighting a few pixels.
            let places = (0..<200).map { (i: Int) -> SIMD2<Float> in
                let column = Float(i % 20), row = Float(i / 20)
                return SIMD2((column + 0.5) / 20 - 0.5, (row + 0.5) / 10 - 0.5)
            }
            let apart = try render([wall.clone(recursive: true)] + places.map { spot($0.x, $0.y, intensity: 40000, angle: 2.4) })
            for place in places {
                let color = apart(Int(64 + place.x * 128), Int(64 - place.y * 128))
                #expect(color.x > 0.1, "\(color) at \(place)")
            }
            #expect(apart(64, 64).x < 0.01)
            let one = try render([wall.clone(recursive: true), spot(0, 0, intensity: 2000, angle: 60)])(64, 64).x
            let all = try render([wall.clone(recursive: true)] + places.map { _ in spot(0, 0, intensity: 20, angle: 60) })(64, 64).x
            #expect(abs(all / one - 2) < 0.02, "\(all) of \(one)")
        }

        @Test("The first eight lights that cast shadows do, as RealityKit's do")
        func shadowLimit() throws {
            func walls(_ count: Int, shadows: Bool) throws -> [Float] {
                var entities: [Entity] = [ModelEntity(mesh: .generatePlane(width: 2, height: 2), materials: [matte(.white) { $0.specular = 0.0 }])]
                let places = (0..<count).map { (i: Int) -> SIMD2<Float> in
                    let column = Float(i % 3 - 1), row = Float(i / 3 - 1)
                    return SIMD2(column * 0.3, row * 0.3)
                }
                for place in places {
                    let spot = SpotLight()
                    spot.light = SpotLightComponent(color: .white, intensity: 4000, innerAngleInDegrees: 14, outerAngleInDegrees: 16, attenuationRadius: 100)
                    spot.position = [place.x, place.y, 1]
                    if shadows { spot.shadow = SpotLightComponent.Shadow() }
                    // Its shadow falls farther from the middle of the light than it is, where the camera sees it.
                    let post = ModelEntity(mesh: .generateBox(size: [0.04, 0.1, 0.04]), materials: [matte(.black)])
                    post.position = [place.x + 0.05, place.y, 0.5]
                    entities += [spot, post]
                }
                let shown = try render(entities)
                return places.map { shown(Int(64 + ($0.x + 0.1) * 128), Int(64 - $0.y * 128)).x }
            }
            for count in [1, 4, 5, 8, 9] {
                let lit = try walls(count, shadows: false), shadowed = try walls(count, shadows: true)
                #expect(lit.allSatisfy { $0 > 0.1 }, "\(lit)")
                let isDark = zip(shadowed, lit).map { $0 < $1 * 0.1 }
                #expect(isDark == (0..<count).map { $0 < 8 }, "\(shadowed) of \(lit)")
            }
        }

        @Test("Lights shine on a surface through an image each, of any size and kind")
        func severalProjectedImages() throws {
            let red = ImageBuffer(width: 8, height: 4, format: .rgba8, pixels: (0..<32).flatMap { _ in [UInt8(255), 0, 0, 255] })
            let green = ImageBuffer(width: 3, height: 5, format: .bgra8, pixels: (0..<15).flatMap { _ in [UInt8(0), 255, 0, 255] })
            let blues: [Float] = [0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1]
            let blue = ImageBuffer(width: 2, height: 2, format: .rgba32Float, pixels: blues.withUnsafeBytes { Array($0) })
            for images in [[red, green], [red, green, blue, red]] {
                var entities: [Entity] = [ModelEntity(mesh: .generatePlane(width: 4, height: 4), materials: [matte(.white) { $0.specular = 0.0 }])]
                let places: [Float] = [-0.4, -0.13, 0.13, 0.4]
                for (image, place) in zip(images, places) {
                    let spot = SpotLight()
                    spot.light = SpotLightComponent(color: .white, intensity: 4000, innerAngleInDegrees: 10, outerAngleInDegrees: 14, attenuationRadius: 100)
                    spot.position = [place, 0, 1]
                    spot.components.set(SpotLightComponent.ProjectiveTexture(texture: try TextureResource(image: image, options: .init(semantic: .raw))))
                    entities.append(spot)
                }
                let shown = try render(entities)
                for (image, place) in zip(images, places) {
                    let at = Int((64 + place * 128).rounded()), color = shown(at, 64)
                    let lit = image == red ? 0 : image == green ? 1 : 2
                    #expect(color[lit] > 0.1 && (0..<3).allSatisfy { $0 == lit || color[$0] < 0.02 }, "\(color) at \(at)")
                }
            }
        }

        #if canImport(Metal)
        @Test("Textures' channels are read from others")
        func swizzles() throws {
            let image = try TextureResource(image: ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 0, 0, 255]), options: .init(semantic: .color))
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            var texture = MaterialParameters.Texture(image)
            texture.swizzle = .init(red: .blue, green: .one, blue: .red, alpha: .alpha)
            material.color = .init(tint: .white, texture: texture)
            let shown = try render([ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [material])])(64, 64)
            #expect(near(shown, SIMD3(0, 1, 1), 0.01), "\(shown)")
        }
        #endif
    }
}

private func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ far: Float = 1e-4) -> Bool { (0..<3).allSatisfy { abs(a[$0] - b[$0]) < far } }

@MainActor
private func hasVideo() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

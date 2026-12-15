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
            if environment == nil { surroundings.lighting.intensityExponent = -30 }
            var encoder = RealityFrameEncoder(scene: scene, environment: surroundings, time: 0)
            encoder.mapsTones = mapsTones
            let backend = try SDLOffscreenRenderBackend(profile: .core)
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
            #expect(alike(sheen, [0.1162, 0.3369]), "\(sheen)")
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

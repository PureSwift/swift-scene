#if os(macOS)
import Foundation
import Metal
import RealityKit
import SceneCore
@testable import SceneReality
import SceneRealityAppleLoading
import SceneRealityPhysics
import Testing

/// `.reality` files written by Apple's RealityKit, read into SceneReality's entities.
@MainActor
@Suite("Reality files", .serialized)
struct RealityFileTests {

    /// Writes an entity with Apple's and reads it with ours.
    private func roundTrip(_ entity: RealityKit.Entity) async throws -> AppleRealityFile {
        // Apple's keeps files by path, so each has its own.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).reality")
        defer { try? FileManager.default.removeItem(at: url) }
        try await entity.write(to: url)
        return try AppleRealityFile(contentsOf: url)
    }

    private func shape(_ made: RealityKit.ShapeResource) async throws -> SceneRealityPhysics.ShapeResource {
        let entity = RealityKit.Entity()
        entity.components.set(RealityKit.CollisionComponent(shapes: [made]))
        let file = try await roundTrip(entity)
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        let collision = try #require(file.entity.components[SceneRealityPhysics.CollisionComponent.self])
        return try #require(collision.shapes.first)
    }

    private func isNear(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-3) -> Bool { simd_distance(a, b) < tolerance }

    @Test func copiesTheTree() async throws {
        let root = RealityKit.Entity()
        root.name = "root"
        let child = RealityKit.ModelEntity(mesh: .generateBox(size: [1, 2, 3]), materials: [
            RealityKit.SimpleMaterial(color: .init(red: 1, green: 0.5, blue: 0, alpha: 1), roughness: 0.25, isMetallic: true),
        ])
        child.name = "box"
        child.transform = .init(scale: [1, 2, 1], rotation: simd_quatf(angle: 1, axis: [0, 1, 0]), translation: [1, 2, 3])
        root.addChild(child)
        let file = try await roundTrip(root)
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        #expect(file.entity.name == "root")
        let copy = try #require(file.entity.children.first as? SceneReality.ModelEntity)
        #expect(copy.name == "box")
        #expect(isNear(copy.position, [1, 2, 3]))
        #expect(isNear(copy.scale, [1, 2, 1]))
        #expect(abs(copy.orientation.angle - 1) < 1e-4)
        let model = try #require(copy.model)
        #expect(isNear(model.mesh.bounds.extents, [1, 2, 3]))
        let part = try #require(model.mesh.contents.models.first?.parts.first)
        let theirs = try #require(child.model?.mesh.contents.models.first?.parts.first)
        #expect(part.positions.elements == theirs.positions.elements)
        #expect(part.normals?.elements == theirs.normals?.elements)
        #expect(part.textureCoordinates?.elements == theirs.textureCoordinates?.elements)
        #expect(part.triangleIndices?.elements == theirs.triangleIndices?.elements)
        let material = try #require(model.materials.first as? SceneReality.SimpleMaterial)
        #expect(material.roughness.scale == 0.25)
        #expect(material.metallic.scale == 1)
        let tint = try #require(material.color.tint.usingColorSpace(.sRGB))
        #expect(abs(tint.greenComponent - 0.5) < 0.01 && abs(tint.redComponent - 1) < 0.01)
    }

    private func pixels(of resource: SceneReality.TextureResource, width: Int, height: Int) throws -> [UInt8] {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .shared
        let read = try #require(device.makeTexture(descriptor: descriptor))
        try resource.copy(to: read)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        read.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return pixels
    }

    @Test func copiesTextures() async throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 32, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 2))
        context.setFillColor(CGColor(colorSpace: space, components: [0, 0.5, 1, 1])!)
        context.fill(CGRect(x: 0, y: 2, width: 8, height: 2))
        let texture = try await RealityKit.TextureResource(image: #require(context.makeImage()),
                                                           options: .init(semantic: .color, compression: .none, mipmapsMode: .none))
        var material = RealityKit.PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .white, texture: .init(texture))
        material.roughness = 0.75
        material.clearcoat = 0.5
        material.blending = .transparent(opacity: 0.25)
        let file = try await roundTrip(RealityKit.ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [material]))
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        let copy = try #require((file.entity as? SceneReality.ModelEntity)?.model?.materials.first as? SceneReality.PhysicallyBasedMaterial)
        #expect(copy.roughness.scale == 0.75)
        #expect(copy.clearcoat.scale == 0.5)
        guard case .transparent(let opacity) = copy.blending else { Issue.record("not transparent"); return }
        #expect(opacity.scale == 0.25)
        let resource = try #require(copy.baseColor.texture?.resource)
        #expect(resource.width == 8 && resource.height == 4)
        let pixels = try pixels(of: resource, width: 8, height: 4)
        #expect(zip(pixels.prefix(4), [0, 128, 255, 255]).allSatisfy { abs(Int($0) - $1) <= 2 }, "\(pixels.prefix(4))")
        #expect(zip(pixels.suffix(4), [255, 0, 0, 255]).allSatisfy { abs(Int($0) - $1) <= 2 }, "\(pixels.suffix(4))")
    }

    @Test func copiesLightsCamerasAndPhysics() async throws {
        let root = RealityKit.Entity()
        let lamp = RealityKit.Entity(), spot = RealityKit.Entity(), sun = RealityKit.Entity(), camera = RealityKit.Entity(), body = RealityKit.Entity()
        lamp.components.set(RealityKit.PointLightComponent(color: .red, intensity: 1234, attenuationRadius: 5))
        spot.components.set(RealityKit.SpotLightComponent(color: .white, intensity: 99, innerAngleInDegrees: 20, outerAngleInDegrees: 40, attenuationRadius: 7))
        sun.components.set(RealityKit.DirectionalLightComponent(color: .white, intensity: 500))
        camera.components.set(RealityKit.PerspectiveCameraComponent(near: 0.5, far: 50, fieldOfViewInDegrees: 35))
        var physics = RealityKit.PhysicsBodyComponent(massProperties: .init(mass: 4), material: .generate(staticFriction: 0.7, dynamicFriction: 0.4, restitution: 0.2), mode: .kinematic)
        physics.isAffectedByGravity = false
        physics.linearDamping = 0.5
        physics.isRotationLocked = (true, false, true)
        body.components.set(physics)
        body.components.set(RealityKit.CollisionComponent(shapes: [.generateSphere(radius: 0.5)], mode: .trigger, filter: .init(group: .init(rawValue: 4), mask: .init(rawValue: 6))))
        body.components.set(RealityKit.OpacityComponent(opacity: 0.5))
        for entity in [lamp, spot, sun, camera, body] { root.addChild(entity) }
        let file = try await roundTrip(root)
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        let children = Array(file.entity.children)
        try #require(children.count == 5)
        #expect(children[0].components[SceneReality.PointLightComponent.self]?.intensity == 1234)
        #expect(children[0].components[SceneReality.PointLightComponent.self]?.attenuationRadius == 5)
        #expect(children[1].components[SceneReality.SpotLightComponent.self]?.outerAngleInDegrees.rounded() == 40)
        #expect(children[2].components[SceneReality.DirectionalLightComponent.self]?.intensity == 500)
        #expect(children[3].components[SceneReality.PerspectiveCameraComponent.self]?.fieldOfViewInDegrees == 35)
        let copy = try #require(children[4].components[SceneRealityPhysics.PhysicsBodyComponent.self])
        #expect(copy.mode == .kinematic && copy.massProperties.mass == 4 && !copy.isAffectedByGravity && copy.linearDamping == 0.5)
        #expect(copy.isRotationLocked == (true, false, true))
        #expect(abs(copy.material.__staticFriction - 0.7) < 1e-6 && abs(copy.material.__dynamicFriction - 0.4) < 1e-6)
        let collision = try #require(children[4].components[SceneRealityPhysics.CollisionComponent.self])
        #expect(collision.mode == .trigger && collision.filter == .init(group: .init(rawValue: 4), mask: .init(rawValue: 6)))
        #expect(children[4].components[SceneReality.OpacityComponent.self]?.opacity == 0.5)
    }

    /// RealityKit gives only a shape's bounds back: the rest is found by rays, and compared by its description.
    @Test func findsRoundShapes() async throws {
        let sphere = try await shape(.generateSphere(radius: 0.4).offsetBy(translation: [1, 2, 3]))
        #expect(isNear(sphere.bounds.center, [1, 2, 3]) && isNear(sphere.bounds.extents, [0.8, 0.8, 0.8]))
        #expect(sphere.kind == "sphere")
        let capsule = try await shape(.generateCapsule(height: 2, radius: 0.3))
        #expect(isNear(capsule.bounds.extents, [0.6, 2, 0.6]), "\(capsule.bounds)")
        #expect(capsule.kind == "capsule")
        let turned = try await shape(.generateCapsule(height: 2, radius: 0.3).offsetBy(rotation: simd_quatf(angle: .pi / 2, axis: [0, 0, 1]), translation: [0, 5, 0]))
        #expect(turned.kind == "capsule")
        #expect(isNear(turned.bounds.extents, [2, 0.6, 0.6]) && isNear(turned.bounds.center, [0, 5, 0]), "\(turned.bounds)")
    }

    @Test func findsBoxes() async throws {
        let plain = try await shape(.generateBox(size: [0.5, 0.6, 0.7]))
        #expect(plain.kind == "box" && isNear(plain.bounds.extents, [0.5, 0.6, 0.7]))
        let tilt = simd_quatf(angle: 0.5, axis: simd_normalize([1, 1, 0]))
        let made = RealityKit.ShapeResource.generateBox(size: [1, 2, 3]).offsetBy(rotation: tilt, translation: [1, 0, 0])
        let turned = try await shape(made)
        #expect(turned.kind == "box")
        #expect(isNear(turned.bounds.extents, made.bounds.extents, 3e-3) && isNear(turned.bounds.center, [1, 0, 0]), "\(turned.bounds)")
    }

    @Test func findsHullsAndMeshes() async throws {
        let corners: [SIMD3<Float>] = [[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1]]
        let hull = try await shape(.generateConvex(from: corners))
        #expect(hull.kind == "convex" && isNear(hull.bounds.min, .zero) && isNear(hull.bounds.max, .one), "\(hull.bounds)")
        #expect(hull.corners.count == 4 && corners.allSatisfy { corner in hull.corners.contains { isNear($0, corner) } }, "\(hull.corners)")

        // A bowl, with an inside that no hull has.
        var positions: [SIMD3<Float>] = [], faces: [UInt16] = []
        for row in 0...6 {
            for column in 0...6 {
                let x = Float(column) / 3 - 1, z = Float(row) / 3 - 1
                positions.append([x, x * x + z * z, z])
                guard row < 6, column < 6 else { continue }
                let i = UInt16(row * 7 + column)
                faces += [i, i + 7, i + 1, i + 1, i + 7, i + 8]
            }
        }
        let mesh = try await shape(.generateStaticMesh(positions: positions, faceIndices: faces))
        #expect(mesh.kind == "staticMesh")
        #expect(mesh.corners.count == positions.count, "\(mesh.corners.count)")
        #expect(positions.allSatisfy { corner in mesh.corners.contains { isNear($0, corner, 2e-3) } })
    }

    private func animation(_ definition: any RealityKit.AnimationDefinition) async throws -> any SceneReality.AnimationDefinition {
        let entity = RealityKit.Entity(), child = RealityKit.Entity()
        child.name = "child"
        entity.addChild(child)
        var library = RealityKit.AnimationLibraryComponent()
        library.animations["move"] = try .generate(with: definition)
        library.defaultKey = "move"
        entity.components.set(library)
        let file = try await roundTrip(entity)
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        let copy = try #require(file.entity.components[SceneReality.AnimationLibraryComponent.self])
        #expect(copy.defaultKey == "move")
        return try #require(copy.animations["move"]).definition
    }

    /// RealityKit gives every curve back as linear, though it plays as made.
    @Test func measuresTimingCurves() async throws {
        let bezier = (SIMD2<Float>(0.1, 0.7), SIMD2<Float>(0.3, 0.9))
        let curves: [(RealityKit.AnimationTimingFunction, SceneReality.AnimationTimingFunction)] = [
            (.linear, .linear), (.easeIn, .easeIn), (.easeOut, .easeOut), (.easeInOut, .easeInOut), (.default, .default),
        ]
        for (theirs, ours) in curves {
            let copy = try await animation(RealityKit.FromToByAnimation<RealityKit.Transform>(
                name: "move", from: .init(translation: [0, 0, 0]), to: .init(translation: [1, 2, 0]), duration: 2, timing: theirs, bindTarget: .transform))
            let tween = try #require(copy as? SceneReality.FromToByAnimation<SceneReality.Transform>)
            #expect(tween.timing == ours && tween.duration == 2 && tween.toValue?.translation == [1, 2, 0])
        }
        let copy = try await animation(RealityKit.FromToByAnimation<Float>(
            name: "fade", from: 0, to: 1, by: nil, duration: 1, timing: .cubicBezier(controlPoint1: bezier.0, controlPoint2: bezier.1), bindTarget: .opacity))
        let fade = try #require(copy as? SceneReality.FromToByAnimation<Float>)
        #expect(fade.bindTarget == .opacity)
        let made = SceneReality.AnimationTimingFunction.cubicBezier(controlPoint1: bezier.0, controlPoint2: bezier.1)
        #expect(stride(from: Float(0), through: 1, by: 0.05).allSatisfy { abs(fade.timing.progress($0) - made.progress($0)) < 2e-3 })
    }

    @Test func copiesOtherAnimations() async throws {
        let view = try #require(try await animation(RealityKit.FromToByAnimation<RealityKit.Transform>(
            name: "by", by: .init(translation: [1, 0, 0]), duration: 1, bindTarget: .entity("child").transform, repeatMode: .autoReverse,
            trimStart: 0.1, delay: 0.5, speed: 2)) as? SceneReality.AnimationView)
        #expect(view.repeatMode == .autoReverse && view.trimStart == 0.1 && view.delay == 0.5 && view.speed == 2)
        let inner = try #require(view.source as? SceneReality.FromToByAnimation<SceneReality.Transform>)
        #expect(inner.bindTarget == .entity("child").transform && inner.byValue?.translation == [1, 0, 0])
        let sampled = try #require(try await animation(RealityKit.SampledAnimation<RealityKit.Transform>(
            frames: [.init(translation: [0, 0, 0]), .init(translation: [0, 1, 0]), .init(translation: [0, 0, 1])], name: "sampled",
            tweenMode: .hold, frameInterval: 0.25, bindTarget: .transform)) as? SceneReality.SampledAnimation<SceneReality.Transform>)
        #expect(sampled.frames.map(\.translation) == [[0, 0, 0], [0, 1, 0], [0, 0, 1]])
        #expect(sampled.tweenMode == .hold && sampled.frameInterval == 0.25)
        let orbit = try #require(try await animation(RealityKit.OrbitAnimation(
            name: "orbit", duration: 3, axis: [0, 1, 0], startTransform: .init(translation: [2, 0, 0]), spinClockwise: true,
            orientToPath: true, rotationCount: 2, bindTarget: .transform)) as? SceneReality.OrbitAnimation)
        #expect(orbit.duration == 3 && orbit.spinClockwise && orbit.orientToPath && orbit.rotationCount == 2 && orbit.startTransform.translation == [2, 0, 0])
    }

    @Test func loadsByItself() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).reality")
        defer { try? FileManager.default.removeItem(at: url) }
        let made = RealityKit.ModelEntity(mesh: .generateSphere(radius: 1), materials: [])
        made.name = "ball"
        try await made.write(to: url)
        let own = try SceneReality.Entity.load(contentsOf: url)
        #expect(own.name == "ball")
        let named = try await SceneReality.Entity(contentsOf: url, withName: "mine")
        #expect(named.name == "mine")
        #expect(named.components[SceneReality.ModelComponent.self] != nil)
        #expect(try SceneReality.Entity.loadModel(contentsOf: url).model != nil)
        #expect(throws: SceneReality.RealityKitError.self) {
            try SceneReality.Entity.load(contentsOf: url.deletingLastPathComponent().appendingPathComponent("none.reality"))
        }
    }

    /// A USD file, read by Apple's and written as a `.reality` file.
    private func usd(_ text: String) async throws -> (theirs: RealityKit.Entity, file: AppleRealityFile) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).usda")
        defer { try? FileManager.default.removeItem(at: url) }
        try text.write(to: url, atomically: true, encoding: .utf8)
        let theirs = try await RealityKit.Entity(contentsOf: url)
        return (theirs, try await roundTrip(theirs))
    }

    /// RealityKit makes one animation of a file's, of views each bound to a child.
    @Test func playsAFilesAnimations() async throws {
        let file = try await usd("""
        #usda 1.0
        (
            defaultPrim = "World"
            startTimeCode = 0
            endTimeCode = 24
            timeCodesPerSecond = 24
            upAxis = "Y"
            metersPerUnit = 1
        )
        def Xform "World"
        {
            def Xform "Outer"
            {
                def Cube "Inner"
                {
                    double3 xformOp:translate.timeSamples = { 0: (0,0,0), 24: (0,2,0) }
                    uniform token[] xformOpOrder = ["xformOp:translate"]
                }
                def Cube "Other"
                {
                    double3 xformOp:translate.timeSamples = { 0: (0,0,0), 24: (0,0,3) }
                    uniform token[] xformOpOrder = ["xformOp:translate"]
                }
            }
        }
        """).file
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        let scene = SceneReality.ARView(frame: .zero).scene
        let anchor = SceneReality.AnchorEntity()
        anchor.addChild(file.entity)
        scene.addAnchor(anchor)
        let animation = try #require(file.entity.availableAnimations.first { $0.name == "default subtree animation" })
        file.entity.playAnimation(animation)
        scene.update(deltaTime: 0)
        scene.update(deltaTime: 0.5)
        let inner = try #require(file.entity.findEntity(named: "Inner")), other = try #require(file.entity.findEntity(named: "Other"))
        #expect(isNear(inner.position, [0, 1, 0], 0.05), "\(inner.position)")
        #expect(isNear(other.position, [0, 0, 1.5], 0.08), "\(other.position)")
        // Its material says it has a clearcoat, and is drawn without.
        let material = try #require(inner.components[SceneReality.ModelComponent.self]?.materials.first as? SceneReality.PhysicallyBasedMaterial)
        #expect(material.clearcoat.scale == 0)
    }

    @Test func copiesRigs() async throws {
        let file = try await usd("""
        #usda 1.0
        (
            defaultPrim = "Rig"
            startTimeCode = 0
            endTimeCode = 24
            timeCodesPerSecond = 24
            upAxis = "Y"
            metersPerUnit = 1
        )
        def SkelRoot "Rig" (
            prepend apiSchemas = ["SkelBindingAPI"]
        )
        {
            def Skeleton "Skel" (
                prepend apiSchemas = ["SkelBindingAPI"]
            )
            {
                uniform token[] joints = ["base", "base/tip"]
                uniform matrix4d[] bindTransforms = [((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,0,1)), ((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,1,0,1))]
                uniform matrix4d[] restTransforms = [((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,0,1)), ((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,1,0,1))]
                rel skel:animationSource = </Rig/Skel/Bend>
                def SkelAnimation "Bend"
                {
                    uniform token[] joints = ["base/tip"]
                    quatf[] rotations.timeSamples = { 0: [(1,0,0,0)], 24: [(0.7071068,0,0,0.7071068)] }
                    half3[] scales = [(1,1,1)]
                    float3[] translations = [(0,1,0)]
                }
            }
            def Mesh "Arm" (
                prepend apiSchemas = ["SkelBindingAPI"]
            )
            {
                int[] faceVertexCounts = [4, 4]
                int[] faceVertexIndices = [0, 1, 3, 2, 2, 3, 5, 4]
                point3f[] points = [(-0.1,0,0), (0.1,0,0), (-0.1,1,0), (0.1,1,0), (-0.1,2,0), (0.1,2,0)]
                uniform token subdivisionScheme = "none"
                int[] primvars:skel:jointIndices = [0, 0, 0, 0, 1, 1] (elementSize = 1
                    interpolation = "vertex")
                float[] primvars:skel:jointWeights = [1, 1, 1, 1, 1, 1] (elementSize = 1
                    interpolation = "vertex")
                rel skel:skeleton = </Rig/Skel>
            }
        }
        """).file
        // Without a material RealityKit draws it with one that can't be read.
        #expect(file.uncopied == ["Rig: AnyMaterial, drawn plain"], "\(file.uncopied)")
        let rig = try #require(file.entity.findEntity(named: "Rig") as? SceneReality.ModelEntity)
        #expect(rig.jointNames == ["base", "base/tip"])
        #expect(isNear(rig.jointTransforms[1].translation, [0, 1, 0]))
        let part = try #require(rig.model?.mesh.contents.models.first?.parts.first)
        #expect(part.jointInfluences?.influences.elements.map(\.jointIndex) == [0, 0, 0, 0, 1, 1])
        let scene = SceneReality.ARView(frame: .zero).scene
        let anchor = SceneReality.AnchorEntity()
        anchor.addChild(file.entity)
        scene.addAnchor(anchor)
        file.entity.playAnimation(try #require(file.entity.availableAnimations.first))
        scene.update(deltaTime: 0)
        scene.update(deltaTime: 0.5)
        let turn = rig.jointTransforms[1].rotation
        #expect(abs(turn.angle - .pi / 4) < 0.05, "\(turn)")
    }

    /// A real model's texture is, but for how it's scaled and packed, what our own USD reader gives.
    @Test func copiesARealModel() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SceneUSDTests/Fixtures/arcade-cruiser.usdz")
        let file = try await roundTrip(RealityKit.Entity(contentsOf: url))
        #expect(file.uncopied.isEmpty, "\(file.uncopied)")
        func model(_ entity: SceneReality.Entity) -> SceneReality.ModelComponent? {
            entity.components[SceneReality.ModelComponent.self] ?? entity.children.lazy.compactMap { model($0) }.first
        }
        let copy = try #require(model(file.entity)), own = try #require(model(SceneReality.Entity.load(contentsOf: url)))
        #expect(copy.mesh.contents.models.first?.parts.first?.positions.count ?? 0 > 10_000)
        func texture(_ model: SceneReality.ModelComponent) throws -> SceneReality.TextureResource {
            try #require((model.materials.first as? SceneReality.PhysicallyBasedMaterial)?.baseColor.texture?.resource)
        }
        func mean(_ resource: SceneReality.TextureResource) throws -> SIMD3<Double> {
            let pixels = try pixels(of: resource, width: resource.width, height: resource.height)
            var sum = SIMD3<Double>()
            for index in stride(from: 0, to: pixels.count, by: 4 * 7) { sum += [Double(pixels[index]), Double(pixels[index + 1]), Double(pixels[index + 2])] }
            return sum / Double((pixels.count + 27) / 28)
        }
        let a = try mean(texture(copy)), b = try mean(texture(own))
        #expect(simd_distance(a, b) < 3, "\(a) \(b)")
    }

    /// What RealityKit has no way to read is named, with where it is.
    @Test func namesWhatItCannotCopy() async throws {
        struct Unknown: RealityKit.Component, Codable { var value = 1 }
        Unknown.registerComponent()
        let entity = RealityKit.Entity()
        entity.name = "odd"
        entity.components.set(Unknown())
        let file = try await roundTrip(entity)
        #expect(file.uncopied == ["odd: Unknown"], "\(file.uncopied)")
    }
}
#else
import Foundation
import SceneReality
import Testing

/// Without Apple's RealityKit there's nothing to read them.
@MainActor
@Suite("Reality files")
struct RealityFileTests {

    @Test func throwsWithoutRealityKit() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).reality")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data([1, 2, 3]).write(to: url)
        #expect(throws: RealityKitError.self) { try Entity.load(contentsOf: url) }
    }
}
#endif

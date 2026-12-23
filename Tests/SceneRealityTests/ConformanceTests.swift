import Foundation
import Observation
import SceneCore
#if canImport(Spatial)
import Spatial
#endif
@testable import SceneReality
@testable import SceneRealityPhysics
import Testing

/// What types can be compared, saved and sent as, as RealityKit's can.
@MainActor
@Suite struct ConformanceTests {

    // MARK: Saving

    /// JSON as RealityKit's own encoder wrote it is read, and written back the same.
    @Test func readsAndWritesEmittersAsAppleDoes() throws {
        let url = try #require(Bundle.module.url(forResource: "emitter", withExtension: "json", subdirectory: "Fixtures"))
        let data = try Data(contentsOf: url)
        let emitter = try JSONDecoder().decode(ParticleEmitterComponent.self, from: data)
        #expect(emitter.emitterShape == .torus && emitter.birthLocation == .vertices(count: SIMD3(2, 3, 4)))
        #expect(emitter.timing == .repeating(warmUp: 0.5, emit: .init(duration: 2, variation: 0.25), idle: .init(duration: 1)))
        #expect(emitter.simulationState == .pause && emitter.burstRequests == 1 && emitter.restartRequests == 1)
        #expect(emitter.mainEmitter.billboardMode == .free(axis: SIMD3(0, 0, 1), variation: 0.5))
        func isNear(_ color: RealityColor, _ linear: [Float]) -> Bool {
            linear.indices.allSatisfy { abs(color.linearRGBA[$0] - linear[$0]) < 1e-4 }
        }
        guard case .evolving(.random(_, let blue), .single(let clear)) = emitter.mainEmitter.color else {
            Issue.record("\(emitter.mainEmitter.color)")
            return
        }
        #expect(isNear(blue, [0, 0, 1, 0.5]) && isNear(clear, [1, 1, 1, 0]))
        #expect(emitter.spawnedEmitter?.imageSequence == .init())

        func compare(_ ours: Any, _ apples: Any, at path: String) {
            if let ours = ours as? [String: Any], let apples = apples as? [String: Any] {
                #expect(Set(ours.keys) == Set(apples.keys), "\(path)")
                for (key, value) in ours { if let other = apples[key] { compare(value, other, at: "\(path).\(key)") } }
            } else if let ours = ours as? [Any], let apples = apples as? [Any] {
                #expect(ours.count == apples.count, "\(path)")
                for (index, pair) in zip(ours, apples).enumerated() { compare(pair.0, pair.1, at: "\(path)[\(index)]") }
            } else if let ours = ours as? NSNumber, let apples = apples as? NSNumber {
                #expect(abs(ours.doubleValue - apples.doubleValue) < 1e-4, "\(path)")
            } else {
                #expect(ours is NSNull && apples is NSNull, "\(path)")
            }
        }
        compare(try JSONSerialization.jsonObject(with: JSONEncoder().encode(emitter)), try JSONSerialization.jsonObject(with: data), at: "")
    }

    @Test func savesPresets() throws {
        typealias Presets = ParticleEmitterComponent.Presets
        for preset in [ParticleEmitterComponent(), Presets.fireworks, Presets.impact, Presets.magic, Presets.rain] {
            let read = try JSONDecoder().decode(ParticleEmitterComponent.self, from: JSONEncoder().encode(preset))
            #expect(read.timing == preset.timing && (read.spawnedEmitter == nil) == (preset.spawnedEmitter == nil))
            #expect(read.mainEmitter.birthRate == preset.mainEmitter.birthRate && read.mainEmitter.imageSequence == preset.mainEmitter.imageSequence)
        }
    }

    @Test func savesTextureOptionsAndBounds() throws {
        func text<T: Encodable>(_ value: T) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        let options = TextureResource.CreateOptions(semantic: .color, compression: .astc(blockSize: .block4x4, quality: .high))
        #expect(try text(options.compression) == #"{"type":{"astc":{"_0":{"block4x4":{}},"_1":{"high":{}}}}}"#)
        #expect(try text(TextureResource.CreateOptions(semantic: .color))
            == #"{"compression":{"type":{"default":{}}},"mipmapsMode":{"allocateAndGenerateAll":{}},"reduceMemoryPeakInternal":false,"semantic":{"color":{}}}"#)
        let read = try JSONDecoder().decode(TextureResource.CreateOptions.self, from: JSONEncoder().encode(options))
        #expect(read.semantic == .color && read.compression == options.compression && read.mipmapsMode == .allocateAndGenerateAll)
        let box = BoundingBox(min: SIMD3(1, 2, 3), max: SIMD3(4, 5, 6))
        #expect(try text(box) == #"{"max":[4,5,6],"min":[1,2,3]}"#)
        #expect(try JSONDecoder().decode(BoundingBox.self, from: JSONEncoder().encode(box)) == box)
    }

    @Test func namesDebugModesAsAppleDoes() {
        typealias Mode = ModelDebugOptionsComponent.VisualizationMode
        #expect(Mode.normal.rawValue == "DerivedNormal" && Mode(rawValue: "VertexUV") == .textureCoordinates)
        #expect(Mode(rawValue: "IlluminationSpecular") == .lightingSpecular && Mode(rawValue: "normal") == nil)
    }

    // MARK: Comparing

    private func texture() throws -> TextureResource {
        try TextureResource(image: ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 0, 0, 255]), options: .init(semantic: .color))
    }

    @Test func comparesTexturesByIdentity() throws {
        let one = try texture(), other = try texture()
        #expect(one == one && one != other)
        typealias Texture = MaterialParameters.Texture
        var changed = Texture(one)
        #expect(changed == Texture(one) && changed != Texture(other))
        changed.sampler = .init(TextureSampler(wrapS: .clamp))
        #expect(changed == Texture(one))
        changed.uvIndex = 1
        #expect(changed != Texture(one))
        #expect(MaterialParameters.Value.textureResource(one) == .textureResource(one) && MaterialParameters.Value.float(1) != .int(1))
        #expect(Set([MaterialColorParameter.texture(one), .texture(one), .texture(other), .color(.white)]).count == 3)
        #expect(Set([MaterialScalarParameter.float(1), 1, .texture(one)]).count == 2)
        #expect(Set([PhysicallyBasedMaterial.Blending.opaque, .transparent(opacity: 0.5), .transparent(opacity: .init(scale: 0.5))]).count == 2)
    }

    @Test func comparesPrograms() async throws {
        var adding = PhysicallyBasedMaterial.Program.Descriptor()
        adding.blendMode = .add
        let one = await PhysicallyBasedMaterial.Program(descriptor: .init()), same = await PhysicallyBasedMaterial.Program(descriptor: .init())
        let other = await PhysicallyBasedMaterial.Program(descriptor: adding)
        #expect(one == same && one != other && Set([one, same, other]).count == 2)
        #expect(await UnlitMaterial.Program(descriptor: .init()) == UnlitMaterial.Program(descriptor: .init()))
        let portal = PortalMaterial.Program.plain
        #expect(portal == portal && portal.descriptor == portal.descriptor && Set([portal, portal]).count == 1)
    }

    @Test func comparesComponents() throws {
        #expect(OpacityComponent(opacity: 0.5) == OpacityComponent(opacity: 0.5) && PerspectiveCameraComponent() == PerspectiveCameraComponent(near: 0.01))
        #expect(PointLightComponent() != PointLightComponent(intensity: 1) && DirectionalLightComponent.Shadow() == .init())
        let one = Entity(), other = Entity()
        #expect(ImageBasedLightReceiverComponent(imageBasedLight: one) != .init(imageBasedLight: other))
        #expect(ImageBasedLightComponent(source: .none) == .init(source: .none) && ImageBasedLightComponent(source: .none) != .init(source: .none, intensityExponent: 1))
        // Whatever their identifiers.
        #expect(SynchronizationComponent() == SynchronizationComponent())
        let a = one.pins.set(named: "a", position: .zero), b = other.pins.set(named: "b", position: .zero)
        let joints = PhysicsJoints([PhysicsFixedJoint(pin0: a, pin1: b)])
        #expect(joints == [PhysicsFixedJoint(pin0: a, pin1: b)] && joints != [PhysicsSphericalJoint(pin0: a, pin1: b)] && joints != [])
        #expect(PhysicsJointsComponent(joints: joints) == .init(joints: joints))
        typealias Catalog = Entity.ConfigurationCatalog
        func choices(_ first: String) throws -> Catalog.ConfigurationSet {
            try .init(id: "s", configurations: [.init(id: "a"), .init(id: "b")], defaultConfigurationId: first)
        }
        #expect(try choices("a") == choices("b"))
        struct First: System { init(scene: SceneReality.Scene) {}; mutating func update(context: SceneUpdateContext) {} }
        struct Second: System { init(scene: SceneReality.Scene) {}; mutating func update(context: SceneUpdateContext) {} }
        #expect(SystemDependency.before(First.self) == .before(First.self) && SystemDependency.before(First.self) != .after(First.self))
        #expect(SystemDependency.before(First.self) != .before(Second.self))
    }

    // MARK: Being

    @Test func areWhatTheyreTakenAs() {
        func isSent<T: Sendable>(_: T.Type) {}
        func isObserved<T: Observation.Observable>(_: T.Type) {}
        func isResource<T: Resource>(_: T.Type) {}
        func isLocalized<T: LocalizedError>(_: T.Type) {}
        isSent(SceneEvents.Update.self)
        isSent(ComponentEvents.DidAdd.self)
        isSent(ShaderGraphMaterial.self)
        isObserved(ModelEntity.self)
        isObserved(AnimationPlaybackController.self)
        isResource(ShapeResource.self)
        isResource(PhysicsMaterialResource.self)
        isResource(BlendShapeWeightsMapping.self)
        isLocalized(ShaderGraphMaterial.LoadError.self)
        let parent = Entity()
        parent.addChild(Entity())
        parent.addChild(Entity())
        #expect(Array(parent.children.makeIterator()) == Array(parent.children))
    }

    #if canImport(Spatial)
    @available(macOS 26.0, iOS 26.0, tvOS 26.0, visionOS 26.0, *)
    @Test func transformsTakeSpatialsTransforms() {
        func moved<T: ProjectiveTransformable3DFloat>(_ value: T, by transform: ProjectiveTransform3DFloat) -> T { value.applying(transform) }
        let moving = ProjectiveTransform3DFloat(Transform(translation: SIMD3(1, 0, 0)).matrix)
        #expect(moved(Transform(translation: SIMD3(0, 2, 0)), by: moving).translation == SIMD3(1, 2, 0))
    }
    #endif
}

import Foundation
import SceneCore
import SceneReality

/// An underwater scene in the spirit of Apple's RealityKit underwater sample, written for SceneReality: rippled sand
/// lit by caustics, swaying seaweed, rocks and coral, a school of fish, an octopus that hides when startled, drifting
/// specks and rising bubbles, all under water-coloured fog. Its fish, octopus, rocks and coral are the demo's USDZ
/// models, made with Meshy, or meshes made in code.
///
/// It exercises custom materials (surface shaders and geometry modifiers), a post-process pass, particle emitters,
/// systems and components, and animated moves together.
@MainActor
public final class UnderwaterScene {

    /// Where the camera looks from: angles round and above a point, and a distance from it.
    public struct Orbit: Sendable {
        public var target = SIMD3<Float>(0, 0.9, 0)
        /// Radians round the target, from +z.
        public var yaw: Float = 0.35
        /// Radians above the horizontal.
        public var pitch: Float = 0.12
        public var distance: Float = 6

        public init() {}

        /// The camera's position.
        public var position: SIMD3<Float> {
            target + SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
        }
    }

    public let root: AnchorEntity
    public let camera: PerspectiveCamera
    public let octopus: ModelEntity
    public private(set) var fish: [ModelEntity] = []
    public private(set) var seaweed: [ModelEntity] = []
    public private(set) var corals: [ModelEntity] = []
    /// Moves on each frame the scene isn't being steered; set it to steer.
    public var orbit = Orbit() { didSet { placeCamera() } }

    private let threat: Entity

    /// Registers the demo's components and systems; call before the first scene is made.
    public static func register() {
        FishComponent.registerComponent()
        ThreatComponent.registerComponent()
        OctopusComponent.registerComponent()
        SchoolBoundsComponent.registerComponent()
        ThreatSystem.registerSystem()
        FlockingSystem.registerSystem()
        OctopusSystem.registerSystem()
    }

    /// Builds the scene in a view, with its water pass. The same seed places everything the same way.
    public init(in view: ARView, fishCount: Int = 36, seed: UInt64 = 7, models: UnderwaterModels = .bundled) throws {
        Self.register()
        var random = SeededRandom(seed: seed)
        let library = UnderwaterShaders.library
        let files: UnderwaterModelFiles?
        switch models {
        case .procedural: files = nil
        case .files(let folder): files = try UnderwaterModelFiles(folder: folder)
        }

        view.environment.background = .color(Material.Color(red: 0.01, green: 0.08, blue: 0.17, alpha: 1))
        view.renderCallbacks.postProcessPass = UnderwaterShaders.waterPass

        root = AnchorEntity(world: .zero)
        threat = Entity()
        threat.components.set(ThreatComponent(position: SIMD3(0, -100, 0), strength: 0))
        root.addChild(threat)
        root.components.set(SchoolBoundsComponent(centre: SIMD3(0, 1.6, 0), radius: 4.5, floor: 0.6, ceiling: 3.4))

        // Light from the surface, and a dim blue fill from the side.
        let sun = DirectionalLight()
        sun.light.color = Material.Color(red: 0.75, green: 0.92, blue: 1, alpha: 1)
        sun.light.intensity = 1500
        sun.look(at: .zero, from: SIMD3(2, 10, 3), relativeTo: nil)
        root.addChild(sun)
        let fill = DirectionalLight()
        fill.light.color = Material.Color(red: 0.2, green: 0.4, blue: 0.7, alpha: 1)
        fill.light.intensity = 450
        fill.look(at: .zero, from: SIMD3(-6, 2, -4), relativeTo: nil)
        root.addChild(fill)

        // The floor.
        let sand = try CustomMaterial(surfaceShader: .init(named: "sandSurface", in: library), lightingModel: .lit)
        root.addChild(ModelEntity(mesh: try UnderwaterMeshes.sand(), materials: [sand]))

        // Rocks, with the seaweed round them.
        var rockMaterial = PhysicallyBasedMaterial()
        rockMaterial.baseColor = .init(tint: Material.Color(red: 0.32, green: 0.33, blue: 0.3, alpha: 1))
        rockMaterial.roughness = 0.9
        let rockPlaces: [(SIMD3<Float>, Float)] = [
            (SIMD3(-1.8, 0, -1.2), 1.3), (SIMD3(2.2, 0, -2.0), 1.7), (SIMD3(-0.6, 0, -3.2), 1.0),
            (SIMD3(3.0, 0, 1.2), 0.9), (SIMD3(-3.2, 0, 1.4), 1.2),
        ]
        for (index, (place, size)) in rockPlaces.enumerated() {
            let rock: ModelEntity
            if let model = files?.rock {
                var material = model.material
                material.roughness = 0.9
                rock = ModelEntity(mesh: model.mesh, materials: [material])
                rock.scale = SIMD3(size, size * 0.8, size)
            } else {
                rock = ModelEntity(mesh: try UnderwaterMeshes.rock(size: size, seed: Float(index) * 2.3),
                                   materials: [rockMaterial])
            }
            // Bedded a little into the sand.
            rock.position = place + SIMD3(0, UnderwaterMeshes.sandHeight(x: place.x, z: place.z) - 0.04 * size, 0)
            rock.orientation = Quaternion(angle: Float(index) * 1.1, around: SIMD3(0, 1, 0))
            root.addChild(rock)
        }

        // Coral by the rocks, where there's a coral model.
        if let model = files?.coral {
            var material = model.material
            material.roughness = 0.7
            let corals: [(SIMD3<Float>, Float)] = [
                (SIMD3(-0.7, 0, -1.9), 0.8), (SIMD3(1.3, 0, -1.4), 0.65), (SIMD3(2.9, 0, -0.2), 0.9),
                (SIMD3(-2.6, 0, 0.3), 0.7), (SIMD3(0.4, 0, -3.6), 1.0), (SIMD3(-1.6, 0, 1.8), 0.55),
            ]
            for (place, size) in corals {
                let coral = ModelEntity(mesh: model.mesh, materials: [material])
                coral.position = place + SIMD3(0, UnderwaterMeshes.sandHeight(x: place.x, z: place.z) - 0.03, 0)
                coral.orientation = Quaternion(angle: random.float(in: 0...(2 * .pi)), around: SIMD3(0, 1, 0))
                coral.scale = SIMD3(repeating: size)
                root.addChild(coral)
                self.corals.append(coral)
            }
        }

        var weed = try CustomMaterial(surfaceShader: .init(named: "seaweedSurface", in: library),
                                      geometryModifier: .init(named: "seaweedSway", in: library), lightingModel: .lit)
        weed.faceCulling = .none
        let blades = try (0..<4).map { variant in
            try UnderwaterMeshes.seaweed(height: 1.6 + Float(variant) * 0.45, width: 0.16 + Float(variant % 2) * 0.05)
        }
        for clump in 0..<14 {
            let anchorRock = rockPlaces[clump % rockPlaces.count].0
            let angle = random.float(in: 0...(2 * .pi))
            let reach = random.float(in: 0.7...2.2)
            let centre = anchorRock + SIMD3(cos(angle), 0, sin(angle)) * reach
            for _ in 0..<Int(random.float(in: 3...7)) {
                var material = weed
                let green = random.float(in: 0.8...1.2)
                material.custom.value = SIMD4(random.float(in: 0.8...1.1), green, random.float(in: 0.7...1.0), 1)
                let blade = ModelEntity(mesh: blades[Int(random.float(in: 0...3.99))], materials: [material])
                let x = centre.x + random.float(in: -0.3...0.3), z = centre.z + random.float(in: -0.3...0.3)
                blade.position = SIMD3(x, UnderwaterMeshes.sandHeight(x: x, z: z) - 0.02, z)
                blade.orientation = Quaternion(angle: random.float(in: 0...(2 * .pi)), around: SIMD3(0, 1, 0))
                blade.scale = SIMD3(repeating: random.float(in: 0.7...1.15))
                root.addChild(blade)
                seaweed.append(blade)
            }
        }

        // The octopus, at home between the rocks.
        var sandy = PhysicallyBasedMaterial()
        sandy.baseColor = .init(tint: Material.Color(red: 0.62, green: 0.45, blue: 0.28, alpha: 1))
        var skin = try CustomMaterial(from: files?.octopus.material ?? sandy,
                                      surfaceShader: .init(named: "octopusSurface", in: library),
                                      geometryModifier: .init(named: "octopusMove", in: library))
        skin.custom.value = SIMD4(1, 1, 1, 0)
        octopus = ModelEntity(mesh: try files?.octopus.mesh ?? UnderwaterMeshes.octopus(), materials: [skin])
        octopus.position = SIMD3(0.4, UnderwaterMeshes.sandHeight(x: 0.4, z: -0.6), -0.6)
        octopus.scale = SIMD3(repeating: 1.5)
        octopus.components.set(OctopusComponent(hidingPlaces: [
            SIMD3(-2.6, UnderwaterMeshes.sandHeight(x: -2.6, z: -0.4), -0.4),
            SIMD3(1.4, UnderwaterMeshes.sandHeight(x: 1.4, z: -3.2), -3.2),
            SIMD3(2.3, UnderwaterMeshes.sandHeight(x: 2.3, z: 0.4), 0.4),
            SIMD3(0.4, UnderwaterMeshes.sandHeight(x: 0.4, z: -0.6), -0.6),
        ]))
        root.addChild(octopus)

        // The school, in three colours: painted on the made fish, tinting the fish model's own.
        let fishMesh = try files?.fish.mesh ?? UnderwaterMeshes.fish()
        let swim = CustomMaterial.GeometryModifier(named: "fishSwim", in: library)
        let scales = try files.map { files in
            try CustomMaterial(from: files.fish.material,
                               surfaceShader: .init(named: "fishTintedSurface", in: library), geometryModifier: swim)
        } ?? CustomMaterial(surfaceShader: .init(named: "fishSurface", in: library), geometryModifier: swim,
                            lightingModel: .lit)
        let colours: [SIMD3<Float>] = files == nil
            ? [SIMD3(0.95, 0.55, 0.12), SIMD3(0.2, 0.45, 0.85), SIMD3(0.95, 0.85, 0.25)]
            : [SIMD3(1, 1, 1), SIMD3(1, 0.7, 0.9), SIMD3(1, 1, 0.55)]
        for index in 0..<fishCount {
            var material = scales
            let colour = colours[index % colours.count] * random.float(in: 0.85...1.1)
            material.custom.value = SIMD4(colour, random.float(in: 0...(2 * .pi)))
            let one = ModelEntity(mesh: fishMesh, materials: [material])
            let start = SIMD3(random.float(in: -2.5...2.5), random.float(in: 1...2.6), random.float(in: -2.5...2.5))
            let heading = SIMD3(random.float(in: -1...1), random.float(in: -0.1...0.1), random.float(in: -1...1))
            let speed = random.float(in: 0.55...0.8)
            one.components.set(FishComponent(velocity: heading.normalized * speed, cruisingSpeed: speed))
            one.look(at: start + heading, from: start, relativeTo: nil)
            one.scale = SIMD3(repeating: random.float(in: 0.8...1.2))
            root.addChild(one)
            fish.append(one)
        }

        // Specks drifting in the water, and bubbles rising from a vent by a rock.
        let specks = Entity()
        // The snow preset brings a soft dot for each particle.
        var snow = ParticleEmitterComponent.Presets.snow
        snow.emitterShape = .box
        snow.birthLocation = .volume
        snow.emitterShapeSize = SIMD3(9, 4, 9)
        snow.speed = 0.03
        snow.speedVariation = 0.02
        snow.birthDirection = .world
        snow.emissionDirection = SIMD3(0.2, -0.3, 0.1)
        snow.mainEmitter.birthRate = 220
        snow.mainEmitter.lifeSpan = 9
        snow.mainEmitter.lifeSpanVariation = 2
        snow.mainEmitter.size = 0.012
        snow.mainEmitter.sizeVariation = 0.006
        snow.mainEmitter.sizeMultiplierAtEndOfLifespan = 1
        snow.mainEmitter.opacityCurve = .gradualFadeInOut
        snow.mainEmitter.billboardMode = .billboard
        snow.mainEmitter.color = .constant(.single(Material.Color(red: 0.8, green: 0.9, blue: 0.95, alpha: 0.5)))
        specks.components.set(snow)
        specks.position = SIMD3(0, 2.5, 0)
        root.addChild(specks)

        let vent = Entity()
        var bubbles = ParticleEmitterComponent.Presets.snow
        bubbles.emitterShape = .point
        bubbles.birthDirection = .world
        bubbles.emissionDirection = SIMD3(0, 1, 0)
        bubbles.speed = 0.5
        bubbles.speedVariation = 0.15
        bubbles.mainEmitter.spreadingAngle = 0.18
        bubbles.mainEmitter.birthRate = 14
        bubbles.mainEmitter.lifeSpan = 6
        bubbles.mainEmitter.lifeSpanVariation = 1
        bubbles.mainEmitter.size = 0.025
        bubbles.mainEmitter.sizeVariation = 0.012
        bubbles.mainEmitter.sizeMultiplierAtEndOfLifespan = 1.8
        bubbles.mainEmitter.acceleration = SIMD3(0, 0.12, 0)
        bubbles.mainEmitter.opacityCurve = .linearFadeOut
        bubbles.mainEmitter.billboardMode = .billboard
        bubbles.mainEmitter.blendMode = .additive
        bubbles.mainEmitter.color = .constant(.single(Material.Color(red: 0.7, green: 0.9, blue: 1, alpha: 0.8)))
        vent.components.set(bubbles)
        vent.position = SIMD3(2.0, 0.6, -1.2)
        root.addChild(vent)

        camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 55
        camera.camera.near = 0.05
        camera.camera.far = 200
        root.addChild(camera)

        view.scene.addAnchor(root)
        placeCamera()
    }

    /// Frightens the fish, and the octopus if it's near, from a point in the world.
    public func scare(at point: SIMD3<Float>) {
        threat.components.set(ThreatComponent(position: point, strength: 1))
    }

    /// Frightens what's along the ray through a point in the view: the octopus if the ray passes near it, otherwise
    /// the water where the ray meets the floor, or 6 m out.
    public func scare(through screenPoint: CGPoint, in view: ARView) {
        guard let ray = view.ray(through: screenPoint) else { return }
        let body = octopus.position(relativeTo: nil) + SIMD3(0, 0.3, 0)
        let along = max(((body - ray.origin) * ray.direction).sum(), 0)
        if (ray.origin + ray.direction * along - body).length < 0.7 {
            scare(at: body)
            return
        }
        var distance: Float = 6
        if ray.direction.y < -0.01 {
            distance = min(distance, -ray.origin.y / ray.direction.y)
        }
        scare(at: ray.origin + ray.direction * distance)
    }

    private func placeCamera() {
        camera.look(at: orbit.target, from: orbit.position, relativeTo: nil)
    }
}

/// SplitMix64, so the same seed lays the scene out the same way everywhere.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func float(in range: ClosedRange<Float>) -> Float {
        Float.random(in: range, using: &self)
    }
}

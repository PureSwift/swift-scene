import Foundation
import SceneCore
import SceneReality

/// A fish in the school: how fast and which way it swims.
public struct FishComponent: Component {
    public var velocity: SIMD3<Float>
    /// Its usual speed, in metres a second.
    public var cruisingSpeed: Float

    public init(velocity: SIMD3<Float>, cruisingSpeed: Float) {
        self.velocity = velocity
        self.cruisingSpeed = cruisingSpeed
    }
}

/// Something the fish and the octopus flee: a point that scares them, its fright fading over a few seconds.
public struct ThreatComponent: Component {
    public var position: SIMD3<Float>
    /// 1 when it's new, falling to 0.
    public var strength: Float

    public init(position: SIMD3<Float>, strength: Float = 1) {
        self.position = position
        self.strength = strength
    }
}

/// The octopus: how alarmed it is, and the places it hides in turn.
public struct OctopusComponent: Component {
    /// 1 when startled, falling back to 0 as it calms.
    public var alarm: Float = 0
    public var hidingPlaces: [SIMD3<Float>]
    public var nextHidingPlace = 0
    /// Seconds before it can be startled again.
    public var recovery: Float = 0

    public init(hidingPlaces: [SIMD3<Float>]) {
        self.hidingPlaces = hidingPlaces
    }
}

/// Where the school keeps to: a space round a centre, above the floor.
public struct SchoolBoundsComponent: Component {
    public var centre: SIMD3<Float>
    public var radius: Float
    public var floor: Float
    public var ceiling: Float

    public init(centre: SIMD3<Float>, radius: Float, floor: Float, ceiling: Float) {
        self.centre = centre
        self.radius = radius
        self.floor = floor
        self.ceiling = ceiling
    }
}

/// The threats in a scene, fading.
struct ThreatSystem: System {
    static let query = EntityQuery(where: .has(ThreatComponent.self))

    init(scene: SceneReality.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(context.deltaTime)
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            var threat = entity.components[ThreatComponent.self]!
            threat.strength = max(threat.strength - dt * 0.4, 0)
            entity.components.set(threat)
        }
    }
}

/// Fish steer toward the school's middle and heading, away from fish too near, threats and the octopus, and back
/// inside the school's bounds; they turn to face the way they swim.
struct FlockingSystem: System {
    static let fish = EntityQuery(where: .has(FishComponent.self))
    static let threats = EntityQuery(where: .has(ThreatComponent.self))
    static let octopus = EntityQuery(where: .has(OctopusComponent.self))
    static let bounds = EntityQuery(where: .has(SchoolBoundsComponent.self))

    static var dependencies: [SystemDependency] { [.after(ThreatSystem.self)] }

    init(scene: SceneReality.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = min(Float(context.deltaTime), 1.0 / 20)
        guard dt > 0 else { return }
        let school = Array(context.entities(matching: Self.fish, updatingSystemWhen: .rendering))
        let threats = context.entities(matching: Self.threats, updatingSystemWhen: .rendering).compactMap { entity in
            entity.components[ThreatComponent.self].flatMap { $0.strength > 0 ? $0 : nil }
        }
        let octopi = context.entities(matching: Self.octopus, updatingSystemWhen: .rendering).map {
            $0.position(relativeTo: nil)
        }
        let bounds = context.entities(matching: Self.bounds, updatingSystemWhen: .rendering)
            .first(where: { _ in true })?.components[SchoolBoundsComponent.self]
            ?? SchoolBoundsComponent(centre: SIMD3(0, 1.5, 0), radius: 5, floor: 0.4, ceiling: 4)

        let positions = school.map { $0.position(relativeTo: nil) }
        let velocities = school.map { $0.components[FishComponent.self]!.velocity }
        for (index, entity) in school.enumerated() {
            var fish = entity.components[FishComponent.self]!
            let position = positions[index]
            var cohesion = SIMD3<Float>.zero, alignment = SIMD3<Float>.zero, separation = SIMD3<Float>.zero
            var neighbours: Float = 0
            for other in school.indices where other != index {
                let offset = positions[other] - position
                let distance = offset.length
                guard distance < 1.4 else { continue }
                cohesion += positions[other]
                alignment += velocities[other]
                neighbours += 1
                if distance < 0.35, distance > 0 {
                    separation -= offset / (distance * distance)
                }
            }
            var steer = separation * 0.08
            if neighbours > 0 {
                steer += (cohesion / neighbours - position) * 0.6
                steer += (alignment / neighbours - fish.velocity) * 0.9
            }
            // Back toward the school's space.
            let fromCentre = position - bounds.centre
            let horizontal = SIMD3(fromCentre.x, 0, fromCentre.z)
            if horizontal.length > bounds.radius {
                steer -= horizontal.normalized * (horizontal.length - bounds.radius) * 1.5
            }
            if position.y < bounds.floor { steer.y += (bounds.floor - position.y) * 4 }
            if position.y > bounds.ceiling { steer.y -= (position.y - bounds.ceiling) * 4 }
            // Away from what frightens them.
            var fright: Float = 0
            for threat in threats {
                let away = position - threat.position
                let distance = away.length
                guard distance < 3, distance > 0 else { continue }
                let push = (3 - distance) / 3 * threat.strength
                steer += away / distance * push * 9
                fright = max(fright, push)
            }
            for octopus in octopi {
                let away = position - (octopus + SIMD3(0, 0.3, 0))
                let distance = away.length
                if distance < 1, distance > 0 { steer += away / distance * (1 - distance) * 3 }
            }

            fish.velocity += steer * dt
            let speed = fish.velocity.length
            let target = fish.cruisingSpeed * (1 + fright * 2.5)
            if speed > 0 {
                let adjusted = speed + (target - speed) * min(dt * 1.5, 1)
                fish.velocity = fish.velocity / speed * min(adjusted, target * 1.6)
            } else {
                fish.velocity = SIMD3(target, 0, 0)
            }
            // Fish swim level more than they climb.
            fish.velocity.y *= 1 - min(dt * 0.8, 1)
            entity.components.set(fish)

            let next = position + fish.velocity * dt
            entity.look(at: next + fish.velocity, from: next, relativeTo: nil)
        }
    }
}

/// The octopus calms over time. A threat close by startles it: it flushes red and jets to its next hiding place.
struct OctopusSystem: System {
    static let octopus = EntityQuery(where: .has(OctopusComponent.self))
    static let threats = EntityQuery(where: .has(ThreatComponent.self))

    static var dependencies: [SystemDependency] { [.after(ThreatSystem.self)] }

    init(scene: SceneReality.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(context.deltaTime)
        let threats = context.entities(matching: Self.threats, updatingSystemWhen: .rendering).compactMap {
            $0.components[ThreatComponent.self]
        }
        for entity in context.entities(matching: Self.octopus, updatingSystemWhen: .rendering) {
            var octopus = entity.components[OctopusComponent.self]!
            octopus.recovery = max(octopus.recovery - dt, 0)
            octopus.alarm = max(octopus.alarm - dt * 0.25, 0)
            let position = entity.position(relativeTo: nil)
            let startled = threats.contains { threat in
                threat.strength > 0.8 && (threat.position - position).length < 1.2
            }
            if startled, octopus.recovery == 0, !octopus.hidingPlaces.isEmpty {
                octopus.alarm = 1
                octopus.recovery = 3
                let place = octopus.hidingPlaces[octopus.nextHidingPlace % octopus.hidingPlaces.count]
                octopus.nextHidingPlace += 1
                var destination = entity.transform
                destination.translation = place
                let heading = atan2(place.x - position.x, place.z - position.z)
                destination.rotation = Quaternion(angle: heading, around: SIMD3(0, 1, 0))
                entity.move(to: destination, relativeTo: entity.parent, duration: 1.6, timingFunction: .easeInOut)
            }
            entity.components.set(octopus)
            if var model = entity.components[ModelComponent.self],
               var material = model.materials.first as? CustomMaterial {
                material.custom.value.w = octopus.alarm
                model.materials[0] = material
                entity.components.set(model)
            }
        }
    }
}

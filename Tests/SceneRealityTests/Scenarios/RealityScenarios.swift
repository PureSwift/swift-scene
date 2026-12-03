#if canImport(SceneReality)
import SceneReality

/// A rotation: SceneCore's quaternion here, simd's in Apple's RealityKit.
typealias Rotation = Quaternion
/// A transform matrix: SceneCore's here, simd's in Apple's RealityKit.
typealias Matrix = Matrix4x4
#else
import RealityKit

typealias Rotation = simd_quatf
typealias Matrix = float4x4
#endif

private func translation(_ t: SIMD3<Float>) -> Matrix {
    Matrix(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(t, 1))
}

/// Where entities end up, and how points, directions and normals convert between them.
@MainActor
enum TransformScenarios {
    static func run() -> Observations {
        var o = Observations()
        let parent = Entity()
        parent.position = SIMD3(1, 0, 0)
        parent.orientation = Rotation(angle: .pi / 2, axis: SIMD3(0, 1, 0))
        parent.scale = SIMD3(2, 2, 2)
        let child = Entity()
        child.position = SIMD3(0, 0, -1)
        parent.addChild(child)
        let other = Entity()
        other.position = SIMD3(0, 4, 0)
        other.orientation = Rotation(angle: .pi / 4, axis: SIMD3(0, 0, 1))

        o.group("hierarchy") { o in
            o.record("child.world", child.position(relativeTo: nil))
            o.record("child.worldScale", child.scale(relativeTo: nil))
            o.record("child.relativeToOther", child.position(relativeTo: other))
            let matrix = child.transformMatrix(relativeTo: nil)
            o.record("child.matrix.column0", SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z))
            o.record("child.matrix.column3", SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z))
        }
        o.group("convert") { o in
            o.record("positionFromChild", other.convert(position: SIMD3(0, 1, 0), from: child))
            o.record("positionToOther", child.convert(position: SIMD3(1, 0, 0), to: other))
            o.record("directionFromParent", other.convert(direction: SIMD3(1, 0, 0), from: parent))
            o.record("directionToWorld", parent.convert(direction: SIMD3(0, 0, -1), to: nil))
            o.record("normalFromParent", other.convert(normal: SIMD3(1, 0, 0), from: parent))
            let moved = other.convert(transform: Transform(scale: SIMD3(1, 1, 1), rotation: Rotation(angle: 0, axis: SIMD3(0, 1, 0)),
                                                           translation: SIMD3(0, 0, 1)), from: parent)
            o.record("transformFromParent.translation", moved.translation)
            o.record("transformFromParent.scale", moved.scale)
        }
        o.group("setters") { o in
            let entity = Entity()
            parent.addChild(entity)
            entity.setPosition(SIMD3(1, 4, 0), relativeTo: nil)
            o.record("setPosition.local", entity.position)
            entity.setScale(SIMD3(1, 1, 1), relativeTo: nil)
            o.record("setScale.local", entity.scale)
            entity.setOrientation(Rotation(angle: 0, axis: SIMD3(0, 1, 0)), relativeTo: nil)
            o.record("setOrientation.forward", entity.convert(direction: SIMD3(0, 0, -1), to: nil))
            entity.setTransformMatrix(translation(SIMD3(3, 3, 3)), relativeTo: other)
            o.record("setTransformMatrix.world", entity.position(relativeTo: nil))
        }
        o.group("preserving") { o in
            let holder = Entity()
            holder.position = SIMD3(5, 0, 0)
            let moved = Entity()
            moved.position = SIMD3(1, 1, 1)
            holder.addChild(moved, preservingWorldTransform: true)
            o.record("local", moved.position)
            moved.removeFromParent(preservingWorldTransform: true)
            o.record("removed", moved.position)
        }
        o.group("look") { o in
            let entity = Entity()
            entity.scale = SIMD3(3, 3, 3)
            entity.look(at: SIMD3(10, 0, 0), from: SIMD3(0, 1, 0), relativeTo: nil)
            o.record("forward", entity.convert(direction: SIMD3(0, 0, -1), to: nil))
            o.record("up", entity.convert(direction: SIMD3(0, 1, 0), to: nil))
            o.record("position", entity.position)
            o.record("scale", entity.scale)
            entity.look(at: .zero, from: SIMD3(0, 0, 0), relativeTo: nil)
            o.record("atItself.position", entity.position)
        }
        o.group("eulerAngles") { o in
            let transform = Transform(pitch: 0.3, yaw: 0.5, roll: 0.7)
            o.record("forward", transform.rotation.act(SIMD3(0, 0, -1)))
            o.record("up", transform.rotation.act(SIMD3(0, 1, 0)))
        }
        return o
    }
}

/// Generated meshes and what their models' bounds are.
@MainActor
enum ResourceScenarios {
    static func run() -> Observations {
        var o = Observations()
        func bounds(_ name: String, _ mesh: MeshResource) {
            o.record(name + ".min", mesh.bounds.min)
            o.record(name + ".max", mesh.bounds.max)
        }
        bounds("box", .generateBox(size: 1))
        bounds("boxSized", .generateBox(size: SIMD3(1, 2, 3)))
        bounds("boxWHD", .generateBox(width: 1, height: 2, depth: 3, cornerRadius: 0))
        bounds("sphere", .generateSphere(radius: 2))
        bounds("planeWH", .generatePlane(width: 2, height: 4))
        bounds("planeWD", .generatePlane(width: 2, depth: 4))
        bounds("cylinder", .generateCylinder(height: 2, radius: 0.5))
        bounds("cone", .generateCone(height: 2, radius: 0.5))

        let parent = Entity()
        parent.position = SIMD3(0, 10, 0)
        let box = ModelEntity(mesh: .generateBox(size: 2), materials: [SimpleMaterial()])
        box.position = SIMD3(3, 0, 0)
        box.orientation = Rotation(angle: .pi / 4, axis: SIMD3(0, 1, 0))
        parent.addChild(box)
        let world = parent.visualBounds(relativeTo: nil)
        o.record("visualBounds.world.min", world.min)
        o.record("visualBounds.world.max", world.max)
        let local = parent.visualBounds(recursive: true, relativeTo: parent)
        o.record("visualBounds.local.center", local.center)
        o.record("visualBounds.local.extents", local.extents)
        o.record("visualBounds.local.boundingRadius", local.boundingRadius)
        o.record("visualBounds.nonRecursive.isEmpty", parent.visualBounds(recursive: false, relativeTo: nil).isEmpty)

        do {
            var descriptor = MeshDescriptor(name: "quad")
            descriptor.positions = MeshBuffers.Positions([SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0)])
            descriptor.primitives = .trianglesAndQuads(triangles: [], quads: [0, 1, 2, 3])
            let mesh = try MeshResource.generate(from: [descriptor])
            o.record("descriptor.quad.max", mesh.bounds.max)
        } catch {
            o.record("descriptor.quad.error", true)
        }
        return o
    }
}

/// What components and materials start as.
@MainActor
enum DefaultScenarios {
    static func run() -> Observations {
        var o = Observations()
        o.record("directional.intensity", DirectionalLightComponent().intensity)
        o.record("point.intensity", PointLightComponent().intensity)
        o.record("point.attenuationRadius", PointLightComponent().attenuationRadius)
        o.record("spot.intensity", SpotLightComponent().intensity)
        o.record("spot.innerAngleInDegrees", SpotLightComponent().innerAngleInDegrees)
        o.record("spot.outerAngleInDegrees", SpotLightComponent().outerAngleInDegrees)
        o.record("spot.attenuationRadius", SpotLightComponent().attenuationRadius)
        let camera = PerspectiveCameraComponent()
        o.record("camera.near", camera.near)
        o.record("camera.far", camera.far)
        o.record("camera.fieldOfViewInDegrees", camera.fieldOfViewInDegrees)
        o.record("opacity", OpacityComponent().opacity)

        let entity = Entity()
        o.record("entity.isEnabled", entity.isEnabled)
        o.record("entity.isActive", entity.isActive)
        o.record("entity.name", entity.name)
        o.record("entity.hasTransform", entity.components.has(Transform.self))
        o.record("modelEntity.hasModel", ModelEntity().components.has(ModelComponent.self))
        o.record("anchorEntity.hasAnchoring", AnchorEntity().components.has(AnchoringComponent.self))
        o.record("pointLight.hasLight", PointLight().components.has(PointLightComponent.self))

        let pbr = PhysicallyBasedMaterial()
        o.record("pbr.metallic", pbr.metallic.scale)
        o.record("pbr.roughness", pbr.roughness.scale)
        o.record("pbr.emissiveIntensity", pbr.emissiveIntensity)
        o.record("pbr.opacityThreshold", pbr.opacityThreshold.map { Observations.text($0) })
        return o
    }
}

/// How animation definitions and resources time, and what playing does outside a scene.
@MainActor
enum AnimationScenarios {
    static func run() -> Observations {
        var o = Observations()
        let fade = FromToByAnimation<Float>(from: 0, to: 1, duration: 2, bindTarget: .opacity)
        o.group("fromToBy") { o in
            o.record("duration", Float(fade.duration))
            o.record("repeatMode", fade.repeatMode)
            o.record("fillMode", fade.fillMode.rawValue)
            o.record("speed", fade.speed)
            o.record("timingIsLinear", fade.timing == .linear)
            o.record("repeated.duration", Float(fade.repeated(count: 3).duration))
            o.record("repeated.trimDuration", fade.repeated(count: 3).trimDuration.map { Observations.text(Float($0)) })
            o.record("repeated.repeatMode", fade.repeated(count: 3).repeatMode)
            o.record("forever.trimDuration", fade.repeatingForever().trimDuration.map { Observations.text(Float($0)) })
            o.record("trimmed.duration", Float(fade.trimmed(start: 0.5, end: 1.5).duration))
        }
        o.group("resources") { o in
            guard let first = try? AnimationResource.generate(with: fade),
                  let second = try? AnimationResource.generate(with: FromToByAnimation<Float>(
                      from: 0, to: 1, duration: 3, bindTarget: .opacity)),
                  let sequence = try? AnimationResource.sequence(with: [first, second]),
                  let group = try? AnimationResource.group(with: [first, second]) else {
                o.record("error", true)
                return
            }
            o.record("generated.name", first.name)
            o.record("generated.duration", Float(first.definition.duration))
            o.record("sequence.duration", Float(sequence.definition.duration))
            o.record("sequence.isGroup", sequence.definition is AnimationGroup)
            if let members = (sequence.definition as? AnimationGroup)?.group {
                o.record("sequence.members", members.count)
                o.record("sequence.last.delay", Float(members.last?.delay ?? -1))
                o.record("sequence.last.duration", Float(members.last?.duration ?? -1))
                o.record("sequence.last.isView", members.last is AnimationView)
            }
            o.record("group.duration", Float(group.definition.duration))
            o.record("repeatCount.duration", Float(first.repeat(count: 2).definition.duration))
            o.record("repeatForever.duration", Float(first.repeat().definition.duration))
            o.record("repeatDuration.duration", Float(first.repeat(duration: 5).definition.duration))
        }
        o.group("definitions") { o in
            let sampled = SampledAnimation<Float>(frames: [0, 1, 2, 3], frameInterval: 0.5, bindTarget: .opacity)
            o.record("sampled.duration", Float(sampled.duration))
            o.record("sampled.end", Float(sampled.end))
            o.record("sampled.tweenMode", sampled.tweenMode)
            o.record("animationGroup.duration", Float(AnimationGroup(group: [
                fade, FromToByAnimation<Float>(from: 0, to: 1, duration: 3, bindTarget: .opacity),
            ]).duration))
            o.record("orbit.duration", Float(OrbitAnimation().duration))
            o.record("orbit.rotationCount", OrbitAnimation().rotationCount)
            o.record("orbit.spinClockwise", OrbitAnimation().spinClockwise)
            o.record("timing.defaultIsEaseInOut", AnimationTimingFunction.default == .easeInOut)
            o.record("handoff.defaultIsReplace", AnimationHandoffType.default == .replace())
        }
        o.group("outsideScene") { o in
            let entity = Entity()
            let target = Transform(scale: SIMD3(1, 1, 1), rotation: Rotation(angle: 0, axis: SIMD3(0, 1, 0)),
                                   translation: SIMD3(1, 2, 3))
            let controller = entity.move(to: target, relativeTo: nil, duration: 0)
            o.record("isValid", controller.isValid)
            o.record("isPlaying", controller.isPlaying)
            o.record("isComplete", controller.isComplete)
            o.record("duration", Float(controller.duration))
            o.record("position", entity.position)
            o.record("availableAnimations", entity.availableAnimations.count)
        }
        return o
    }
}

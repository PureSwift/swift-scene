import Foundation
import SceneCore

// What animations can play besides transforms, opacity and parameters: skeletons' joints, blend shapes' weights,
// materials' values, how much an entity faces the camera, and inverse kinematics' targets.

// MARK: - Joints and blend shapes

extension JointTransforms: Interpolable {
    static func mix(_ a: JointTransforms, _ b: JointTransforms, _ t: Float) -> JointTransforms {
        JointTransforms(b.indices.map { $0 < a.count ? Transform.mix(a[$0], b[$0], t) : b[$0] })
    }

    static func add(_ a: JointTransforms, _ b: JointTransforms) -> JointTransforms {
        JointTransforms(b.indices.map { $0 < a.count ? Transform.add(a[$0], b[$0]) : b[$0] })
    }

    static func difference(from a: JointTransforms, to b: JointTransforms) -> JointTransforms {
        JointTransforms(b.indices.map { $0 < a.count ? Transform.difference(from: a[$0], to: b[$0]) : b[$0] })
    }
}

extension BlendShapeWeights: Interpolable {
    static func mix(_ a: BlendShapeWeights, _ b: BlendShapeWeights, _ t: Float) -> BlendShapeWeights {
        BlendShapeWeights(b.indices.map { $0 < a.count ? a[$0] + (b[$0] - a[$0]) * t : b[$0] })
    }

    static func add(_ a: BlendShapeWeights, _ b: BlendShapeWeights) -> BlendShapeWeights {
        BlendShapeWeights(b.indices.map { $0 < a.count ? a[$0] + b[$0] : b[$0] })
    }

    static func difference(from a: BlendShapeWeights, to b: BlendShapeWeights) -> BlendShapeWeights {
        BlendShapeWeights(b.indices.map { $0 < a.count ? b[$0] - a[$0] : b[$0] })
    }
}

extension JointTransforms: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([Transform].self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(elements)
    }
}

extension BlendShapeWeights: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([Float].self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(elements)
    }
}

/// Which joints or weights, by name, an animation's values are for, and which parts of the joints' transforms it plays.
/// Without names they're in the skeleton's, or the mesh's, own order.
struct AnimationMask {
    var names: [String] = []
    var isScaleAnimated = true
    var isRotationAnimated = true
    var isTranslationAnimated = true

    private var isWhole: Bool { names.isEmpty && isScaleAnimated && isRotationAnimated && isTranslationAnimated }

    /// Where each of its values goes on an entity; nil for all of them in order.
    @MainActor
    func places(in entity: Entity, _ kind: ResolvedBindTarget) -> [Int?]? {
        guard !names.isEmpty else { return nil }
        let known: [String]
        switch kind {
        case .joints(let pose): known = entity.pose(pose)?.jointNames ?? []
        case .blendShapes(let place): known = entity.blendShapeWeights(place)?.weightNames ?? []
        default: return nil
        }
        let indices = Dictionary(known.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return names.map { indices[$0] }
    }

    /// The values it's for, out of all of them.
    func picked<V>(from value: V, _ places: [Int?]?) -> V {
        guard let places else { return value }
        if let joints = value as? JointTransforms {
            let picked = JointTransforms(places.map { $0.flatMap { $0 < joints.count ? joints[$0] : nil } ?? .identity })
            return picked as? V ?? value
        }
        if let weights = value as? BlendShapeWeights {
            let picked = BlendShapeWeights(places.map { $0.flatMap { $0 < weights.count ? weights[$0] : nil } ?? 0 })
            return picked as? V ?? value
        }
        return value
    }

    /// How its values go over what's beneath: only where they belong.
    func merge(_ places: [Int?]?) -> ValueMerge? {
        guard !isWhole else { return nil }
        return { beneath, value, weight in
            if var joints = beneath as? JointTransforms, let values = value as? JointTransforms {
                for (index, transform) in values.enumerated() {
                    guard let place = places.map({ $0.indices.contains(index) ? $0[index] : nil }) ?? index,
                          place < joints.count else { continue }
                    let mixed = Transform.mix(joints[place], transform, weight)
                    if isScaleAnimated { joints[place].scale = mixed.scale }
                    if isRotationAnimated { joints[place].rotation = mixed.rotation }
                    if isTranslationAnimated { joints[place].translation = mixed.translation }
                }
                return joints
            }
            if var weights = beneath as? BlendShapeWeights, let values = value as? BlendShapeWeights {
                for (index, own) in values.enumerated() {
                    guard let place = places.map({ $0.indices.contains(index) ? $0[index] : nil }) ?? index,
                          place < weights.count else { continue }
                    weights[place] += (own - weights[place]) * weight
                }
                return weights
            }
            return value
        }
    }
}

public extension FromToByAnimation where Value == JointTransforms {

    /// The joints its values are for; none for all of the skeleton's, in order.
    var jointNames: [String] {
        get { mask.names }
        set { mask.names = newValue }
    }

    var isScaleAnimated: Bool {
        get { mask.isScaleAnimated }
        set { mask.isScaleAnimated = newValue }
    }

    var isRotationAnimated: Bool {
        get { mask.isRotationAnimated }
        set { mask.isRotationAnimated = newValue }
    }

    var isTranslationAnimated: Bool {
        get { mask.isTranslationAnimated }
        set { mask.isTranslationAnimated = newValue }
    }

    init(jointNames: [String], name: String = "", isScaleAnimated: Bool = true, isRotationAnimated: Bool = true,
         isTranslationAnimated: Bool = true, from: Value? = nil, to: Value? = nil, by: Value? = nil,
         duration: TimeInterval = 1.0, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false,
         bindTarget: BindTarget? = nil, blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none,
         fillMode: AnimationFillMode = [], trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil,
         trimDuration: TimeInterval? = nil, offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.init(name: name, from: from, to: to, by: by, duration: duration, timing: timing, isAdditive: isAdditive,
                  bindTarget: bindTarget, blendLayer: blendLayer, repeatMode: repeatMode, fillMode: fillMode,
                  trimStart: trimStart, trimEnd: trimEnd, trimDuration: trimDuration, offset: offset, delay: delay,
                  speed: speed)
        mask = AnimationMask(names: jointNames, isScaleAnimated: isScaleAnimated,
                             isRotationAnimated: isRotationAnimated, isTranslationAnimated: isTranslationAnimated)
    }
}

public extension FromToByAnimation where Value == BlendShapeWeights {

    /// The blend shapes its values are for; none for all of the mesh's, in order.
    var weightNames: [String] {
        get { mask.names }
        set { mask.names = newValue }
    }

    init(weightNames: [String], name: String = "", from: Value? = nil, to: Value? = nil, by: Value? = nil,
         duration: TimeInterval = 1.0, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false,
         bindTarget: BindTarget? = nil, blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none,
         fillMode: AnimationFillMode = [], trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil,
         trimDuration: TimeInterval? = nil, offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.init(name: name, from: from, to: to, by: by, duration: duration, timing: timing, isAdditive: isAdditive,
                  bindTarget: bindTarget, blendLayer: blendLayer, repeatMode: repeatMode, fillMode: fillMode,
                  trimStart: trimStart, trimEnd: trimEnd, trimDuration: trimDuration, offset: offset, delay: delay,
                  speed: speed)
        mask = AnimationMask(names: weightNames)
    }
}

public extension SampledAnimation {

    /// `isAdditive`, by its other name.
    var additive: Bool {
        get { isAdditive }
        set { isAdditive = newValue }
    }
}

public extension OrbitAnimation {

    /// `isAdditive`, by its other name.
    var additive: Bool {
        get { isAdditive }
        set { isAdditive = newValue }
    }
}

public extension SampledAnimation where Value == JointTransforms {

    /// The joints its values are for; none for all of the skeleton's, in order.
    var jointNames: [String] {
        get { mask.names }
        set { mask.names = newValue }
    }

    var isScaleAnimated: Bool {
        get { mask.isScaleAnimated }
        set { mask.isScaleAnimated = newValue }
    }

    var isRotationAnimated: Bool {
        get { mask.isRotationAnimated }
        set { mask.isRotationAnimated = newValue }
    }

    var isTranslationAnimated: Bool {
        get { mask.isTranslationAnimated }
        set { mask.isTranslationAnimated = newValue }
    }

    init(jointNames: [String], frames: [Value], name: String = "", tweenMode: TweenMode = .linear,
         frameInterval: Float = 1.0 / 30.0, isAdditive: Bool = false, isScaleAnimated: Bool = true,
         isRotationAnimated: Bool = true, isTranslationAnimated: Bool = true, bindTarget: BindTarget? = nil,
         blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
         trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
         offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.init(frames: frames, name: name, tweenMode: tweenMode, frameInterval: frameInterval, isAdditive: isAdditive,
                  bindTarget: bindTarget, blendLayer: blendLayer, repeatMode: repeatMode, fillMode: fillMode,
                  trimStart: trimStart, trimEnd: trimEnd, trimDuration: trimDuration, offset: offset, delay: delay,
                  speed: speed)
        mask = AnimationMask(names: jointNames, isScaleAnimated: isScaleAnimated,
                             isRotationAnimated: isRotationAnimated, isTranslationAnimated: isTranslationAnimated)
    }
}

public extension SampledAnimation where Value == BlendShapeWeights {

    /// The blend shapes its values are for; none for all of the mesh's, in order.
    var weightNames: [String] {
        get { mask.names }
        set { mask.names = newValue }
    }

    init(weightNames: [String], frames: [Value], name: String = "", tweenMode: TweenMode = .linear,
         frameInterval: Float = 1.0 / 30.0, isAdditive: Bool = false, bindTarget: BindTarget? = nil,
         blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
         trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
         offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.init(frames: frames, name: name, tweenMode: tweenMode, frameInterval: frameInterval, isAdditive: isAdditive,
                  bindTarget: bindTarget, blendLayer: blendLayer, repeatMode: repeatMode, fillMode: fillMode,
                  trimStart: trimStart, trimEnd: trimEnd, trimDuration: trimDuration, offset: offset, delay: delay,
                  speed: speed)
        mask = AnimationMask(names: weightNames)
    }
}

// MARK: - Entities' values

extension Entity {

    func pose(_ id: String?) -> SkeletalPose? {
        guard let poses = components[SkeletalPosesComponent.self]?.poses else { return nil }
        return id.map { poses[$0] } ?? poses.default
    }

    func blendShapeWeights(_ place: BlendShapePlace) -> BlendShapeWeightsData? {
        guard let set = components[BlendShapeWeightsComponent.self]?.weightSet else {
            // A mesh with blend shapes gets its weights as they're first animated.
            guard let mesh = components[ModelComponent.self]?.mesh else { return nil }
            return BlendShapeWeightsSet(BlendShapeWeightsMapping(meshResource: mesh).data).entry(place)
        }
        return set.entry(place)
    }

    /// What a target besides a transform, an opacity or a parameter holds.
    func animatedValue(_ target: ResolvedBindTarget) -> Any? {
        switch target {
        case .joints(let pose): return self.pose(pose)?.jointTransforms
        case .blendShapes(let place): return blendShapeWeights(place)?.weights
        case .billboardBlendFactor: return components[BillboardComponent.self]?.blendFactor
        case .rootMotion: return Transform.identity
        case .material(let index, let name):
            guard let materials = components[ModelComponent.self]?.materials, materials.indices.contains(index),
                  let material = materials[index] as? any AnimatableMaterial else { return nil }
            return material.animatedValue(name)
        case .constraintTarget(let solver, let id):
            return components[IKComponent.self]?.solver(solver)?.constraints[id]?.target
        case .constraintLookAt(let solver, let id):
            return components[IKComponent.self]?.solver(solver)?.constraints[id]?.lookAtTargetPosition
        default: return nil
        }
    }

    /// Puts a value in such a target; false for another.
    func setAnimatedValue(_ value: Any, _ target: ResolvedBindTarget) -> Bool {
        switch target {
        case .joints(let id):
            guard let value = value as? JointTransforms, var component = components[SkeletalPosesComponent.self],
                  var pose = pose(id) else { return true }
            pose.jointTransforms = value
            component.poses.set(pose)
            components.set(component)
        case .blendShapes(let place):
            guard let value = value as? BlendShapeWeights, let mesh = components[ModelComponent.self]?.mesh,
                  var data = blendShapeWeights(place) else { return true }
            var component = components[BlendShapeWeightsComponent.self]
                ?? BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            data.weights = value
            component.weightSet.set(data)
            components.set(component)
        case .billboardBlendFactor:
            guard let value = value as? Float, var component = components[BillboardComponent.self] else { return true }
            component.blendFactor = value
            components.set(component)
        case .rootMotion:
            // It moves the entity on, from where it is, in its own space.
            guard let value = value as? Transform else { return true }
            let event = AnimationEvents.RootMotionDidUpdate(entity: self, deltaTime: scene?.animationDeltaTime ?? 0,
                                                            rootMotionTransform: value, answer: .init())
            scene?.post(event)
            guard !event.suppressesAutomaticApplication else { return true }
            transform = Transform(matrix: transform.matrix * value.matrix)
        case .material(let index, let name):
            guard var model = components[ModelComponent.self], model.materials.indices.contains(index),
                  var material = model.materials[index] as? any AnimatableMaterial else { return true }
            material.setAnimatedValue(value, name)
            model.materials[index] = material
            components.set(model)
        case .constraintTarget(let solver, let id):
            guard let value = value as? Transform else { return true }
            components[IKComponent.self]?.solver(solver)?.constraints[id]?.target = value
        case .constraintLookAt(let solver, let id):
            guard let value = value as? SIMD3<Float> else { return true }
            components[IKComponent.self]?.solver(solver)?.constraints[id]?.lookAtTargetPosition = value
        default: return false
        }
        return true
    }
}

extension BlendShapeWeightsSet {
    func entry(_ place: BlendShapePlace) -> BlendShapeWeightsData? {
        switch place {
        case .index(let position): dropFirst(position).first
        case .id(let id): self[id]
        }
    }
}

// MARK: - Materials

/// A material whose values animations can play.
protocol AnimatableMaterial: Material {
    func animatedValue(_ name: String) -> Any?
    mutating func setAnimatedValue(_ value: Any, _ name: String)
}

extension Material.Color {

    /// The colour of an animated value, red, green, blue and alpha in linear light; three leave its alpha.
    func animated(_ value: Any) -> Material.Color {
        if let value = value as? SIMD4<Float> { return .make(linear: value) }
        if let value = value as? SIMD3<Float> {
            return .make(linear: SIMD4(value.x, value.y, value.z, linearRGBA.w))
        }
        return self
    }
}

/// What animations can play of the materials with a physical surface's values.
private protocol SurfaceMaterial: AnimatableMaterial {
    var baseColor: PhysicallyBasedMaterial.BaseColor { get set }
    var metallic: PhysicallyBasedMaterial.Metallic { get set }
    var roughness: PhysicallyBasedMaterial.Roughness { get set }
    var emissiveColor: PhysicallyBasedMaterial.EmissiveColor { get set }
    var specular: PhysicallyBasedMaterial.Specular { get set }
    var clearcoat: PhysicallyBasedMaterial.Clearcoat { get set }
    var clearcoatRoughness: PhysicallyBasedMaterial.ClearcoatRoughness { get set }
    var opacityThreshold: Float? { get set }
    var textureCoordinateTransform: MaterialParameterTypes.TextureCoordinateTransform { get set }
    var secondaryTextureCoordinateTransform: MaterialParameterTypes.TextureCoordinateTransform { get set }
}

private extension SurfaceMaterial {

    func surfaceValue(_ name: String) -> Any? {
        switch name {
        case "baseColorTint": baseColor.tint.linearRGBA
        case "metallicScale": metallic.scale
        case "roughnessScale": roughness.scale
        case "emissiveColor": emissiveColor.color.linearRGBA
        case "specularScale": specular.scale
        case "clearcoatScale": clearcoat.scale
        case "clearcoatRoughnessScale": clearcoatRoughness.scale
        case "opacityThreshold": opacityThreshold ?? 0
        case "textureCoordinate.offset": textureCoordinateTransform.offset
        case "secondaryTextureCoordinate.offset": secondaryTextureCoordinateTransform.offset
        default: nil
        }
    }

    mutating func setSurfaceValue(_ value: Any, _ name: String) {
        let number = value as? Float
        switch name {
        case "baseColorTint": baseColor.tint = baseColor.tint.animated(value)
        case "metallicScale": metallic.scale = number ?? metallic.scale
        case "roughnessScale": roughness.scale = number ?? roughness.scale
        case "emissiveColor": emissiveColor.color = emissiveColor.color.animated(value)
        case "specularScale": specular.scale = number ?? specular.scale
        case "clearcoatScale": clearcoat.scale = number ?? clearcoat.scale
        case "clearcoatRoughnessScale": clearcoatRoughness.scale = number ?? clearcoatRoughness.scale
        case "opacityThreshold": opacityThreshold = number ?? opacityThreshold
        case "textureCoordinate.offset":
            textureCoordinateTransform.offset = value as? SIMD2<Float> ?? textureCoordinateTransform.offset
        case "secondaryTextureCoordinate.offset":
            secondaryTextureCoordinateTransform.offset = value as? SIMD2<Float> ?? secondaryTextureCoordinateTransform.offset
        default: return
        }
    }
}

extension PhysicallyBasedMaterial: SurfaceMaterial {
    func animatedValue(_ name: String) -> Any? {
        switch name {
        case "emissiveIntensity": emissiveIntensity
        case "sheenTint": (sheen?.tint ?? .black).linearRGBA
        case "anisotropyLevelScale": anisotropyLevel.scale
        case "anisotropyAngleScale": anisotropyAngle.scale
        default: surfaceValue(name)
        }
    }

    mutating func setAnimatedValue(_ value: Any, _ name: String) {
        switch name {
        case "emissiveIntensity": emissiveIntensity = value as? Float ?? emissiveIntensity
        case "sheenTint":
            var sheen = sheen ?? SheenColor(tint: .black)
            sheen.tint = sheen.tint.animated(value)
            self.sheen = sheen
        case "anisotropyLevelScale": anisotropyLevel.scale = value as? Float ?? anisotropyLevel.scale
        case "anisotropyAngleScale": anisotropyAngle.scale = value as? Float ?? anisotropyAngle.scale
        default: setSurfaceValue(value, name)
        }
    }
}

extension CustomMaterial: SurfaceMaterial {
    func animatedValue(_ name: String) -> Any? {
        name == "customValue" ? custom.value : surfaceValue(name)
    }

    mutating func setAnimatedValue(_ value: Any, _ name: String) {
        guard name == "customValue" else { return setSurfaceValue(value, name) }
        custom.value = value as? SIMD4<Float> ?? custom.value
    }
}

extension SimpleMaterial: AnimatableMaterial {
    func animatedValue(_ name: String) -> Any? {
        switch name {
        case "baseColorTint": color.tint.linearRGBA
        case "metallicScale": metallic.scale
        case "roughnessScale": roughness.scale
        default: nil
        }
    }

    mutating func setAnimatedValue(_ value: Any, _ name: String) {
        switch name {
        case "baseColorTint": color.tint = color.tint.animated(value)
        case "metallicScale": metallic.scale = value as? Float ?? metallic.scale
        case "roughnessScale": roughness.scale = value as? Float ?? roughness.scale
        default: return
        }
    }
}

extension UnlitMaterial: AnimatableMaterial {
    func animatedValue(_ name: String) -> Any? {
        switch name {
        case "baseColorTint": color.tint.linearRGBA
        case "opacityThreshold": opacityThreshold ?? 0
        case "textureCoordinate.offset": textureCoordinateTransform.offset
        case "secondaryTextureCoordinate.offset": secondaryTextureCoordinateTransform.offset
        default: nil
        }
    }

    mutating func setAnimatedValue(_ value: Any, _ name: String) {
        switch name {
        case "baseColorTint": color.tint = color.tint.animated(value)
        case "opacityThreshold": opacityThreshold = value as? Float ?? opacityThreshold
        case "textureCoordinate.offset":
            textureCoordinateTransform.offset = value as? SIMD2<Float> ?? textureCoordinateTransform.offset
        case "secondaryTextureCoordinate.offset":
            secondaryTextureCoordinateTransform.offset = value as? SIMD2<Float> ?? secondaryTextureCoordinateTransform.offset
        default: return
        }
    }
}

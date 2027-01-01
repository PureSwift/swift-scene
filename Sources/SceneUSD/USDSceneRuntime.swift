import SceneCore
import SceneFormats
import SceneGraph

/// Plays a USD stage's time samples and skins its UsdSkel meshes. `USDSceneDecoder` adds one to `Scene.systems` when
/// the stage animates, posed at its start time code.
///
/// - **Time.** `time` is seconds from the start; the time code is `startTimeCode + time × timeCodesPerSecond`,
///   wrapped into the stage's range when `loops`, otherwise held at its ends.
/// - **Values.** As in USD, an attribute with time samples takes them over its default. Between samples values
///   interpolate linearly, quaternions spherically; before the first and after the last they hold.
/// - **Transforms.** A prim whose operations have samples is re-posed from them each update, its reset of the
///   parent's transform included.
/// - **Visibility.** A prim whose visibility has samples is shown or hidden by the last at or before the time.
/// - **Points.** A mesh whose points have samples is rebuilt from them, its face normals with them.
/// - **Skinning.** Each joint's local transform comes from the skeleton's `SkelAnimation`, or its rest transform for
///   joints the animation doesn't name. A point moves by the influences' weighted sum of joint skel-space
///   transform × inverse bind transform, after the mesh's `geomBindTransform`, as `UsdSkel` skins. The result is in
///   the skeleton's space, so the mesh's own transform doesn't move it.
public final class USDSceneRuntime: SceneSystem {
    public var loops = true
    public var speed: Float = 1
    /// Seconds since the start time code.
    public var time: Double = 0
    public let startTimeCode: Double
    public let endTimeCode: Double
    public let timeCodesPerSecond: Double

    struct TransformTrack {
        var node: Node
        var operations: [USDTransformOperation]
        var resets: Bool
    }

    struct VisibilityTrack {
        var node: Node
        var samples: [(time: Double, isHidden: Bool)]
    }

    struct PointsTrack {
        var node: Node
        var prim: USDPrim
        var samples: [(time: Double, points: [SIMD3<Float>])]
    }

    struct Skeleton {
        var node: Node
        var path = ""
        var joints: [String]
        var parents: [Int?]
        var inverseBinds: [Matrix4x4]
        var rest: [Matrix4x4]
        var animation: USDSkelAnimation?
        /// Each of the animation's joints' index among the skeleton's.
        var animated: [Int?]
        /// A node for each joint, once `takeSkins()` has made them, which are then posed.
        var jointNodes: [Node] = []
    }

    struct Skin {
        var node: Node
        var base: MeshBuffer
        var skeleton: Int
        var geometryBind: Matrix4x4
        var faceNormals: Bool
        /// The mesh's blend shapes, each with its index among the animation's, and each vertex's point.
        var blendShapes: [(shape: USDBlendShape, channel: Int?)] = []
        var pointIndices: [Int] = []
        /// The node of the `SkelRoot` it's below, if it's below one.
        var root: Node?
        /// The blend shapes' names, in order.
        var shapeNames: [String] = []
    }

    var transforms: [TransformTrack] = []
    var visibilities: [VisibilityTrack] = []
    var points: [PointsTrack] = []
    var skeletons: [Skeleton] = []
    var skins: [Skin] = []
    weak var root: Node?

    init(startTimeCode: Double, endTimeCode: Double, timeCodesPerSecond: Double) {
        self.startTimeCode = startTimeCode
        self.endTimeCode = max(endTimeCode, startTimeCode)
        self.timeCodesPerSecond = timeCodesPerSecond
    }

    var isEmpty: Bool { transforms.isEmpty && visibilities.isEmpty && points.isEmpty && skins.isEmpty }

    /// The time code `time` plays.
    public var timeCode: Double {
        let code = startTimeCode + time * timeCodesPerSecond
        let length = endTimeCode - startTimeCode
        if loops, length > 0 {
            let wrapped = (code - startTimeCode).truncatingRemainder(dividingBy: length)
            return startTimeCode + (wrapped < 0 ? wrapped + length : wrapped)
        }
        return min(max(code, startTimeCode), endTimeCode)
    }

    public func update(_ scene: Scene, by delta: Duration) {
        let seconds = Double(delta.components.seconds) + Double(delta.components.attoseconds) / 1e18
        guard seconds.isFinite, speed.isFinite else { return }
        time += seconds * Double(speed)
        try? apply(at: timeCode)
    }

    /// Poses the scene at `timeCode`.
    public func apply(at timeCode: Double) throws(SceneFormatError) {
        for track in transforms {
            var local = Matrix4x4.identity
            for operation in track.operations { local *= try operation.matrix(operation.components(at: timeCode)) }
            if track.resets {
                // Relative to the stage's root, not the scene's: the root node carries the units and up axis.
                let rootWorld = root?.worldTransform ?? .identity
                let parentWorld = track.node.parent?.worldTransform ?? .identity
                guard let inverse = (rootWorld.inverted.map { $0 * parentWorld })?.inverted else {
                    throw .unsupported("USD reset under singular parent")
                }
                local = inverse * local
            }
            try USDTransform.assign(local, to: track.node)
        }
        for track in visibilities {
            let hidden = (track.samples.last { $0.time <= timeCode } ?? track.samples[0]).isHidden
            if track.node.isHidden != hidden { track.node.isHidden = hidden }
        }
        for track in points {
            let built = try USDMesh.build(track.prim, points: Self.sample(track.samples, at: timeCode))
            var mesh = built.mesh
            mesh.bounds = BoundingBox(points: mesh.positions)
            track.node.geometry?.source = .mesh(mesh)
            if let skin = skins.firstIndex(where: { $0.node === track.node }) { skins[skin].base = built.mesh }
        }
        for skeleton in skeletons where !skeleton.jointNodes.isEmpty {
            for (joint, local) in zip(skeleton.jointNodes, Self.localTransforms(skeleton, at: timeCode)) { joint.transform = local }
        }
        guard !skins.isEmpty else { return }
        let skinning = skeletons.map { skinningTransforms($0, at: timeCode) }
        for skin in skins {
            track(skin, skinning[skin.skeleton], skeleton: skeletons[skin.skeleton].node, timeCode: timeCode)
        }
    }

    /// Each joint's skel-space transform × inverse bind transform.
    func skinningTransforms(_ skeleton: Skeleton, at timeCode: Double) -> [Matrix4x4] {
        let locals = Self.localTransforms(skeleton, at: timeCode)
        var world = [Matrix4x4](repeating: .identity, count: locals.count)
        for index in locals.indices {
            world[index] = skeleton.parents[index].map { world[$0] * locals[index] } ?? locals[index]
        }
        return zip(world, skeleton.inverseBinds).map { $0 * $1 }
    }

    /// Each joint's transform in its parent's space.
    static func localTransforms(_ skeleton: Skeleton, at timeCode: Double) -> [Matrix4x4] {
        var locals = skeleton.rest
        if let animation = skeleton.animation {
            let translations = Self.sample(animation.translations, at: timeCode, slerp: false)
            let rotations = Self.sample(animation.rotations, at: timeCode, slerp: true)
            let scales = Self.sample(animation.scales, at: timeCode, slerp: false)
            for (index, joint) in skeleton.animated.enumerated() {
                guard let joint else { continue }
                guard translations != nil || rotations != nil || scales != nil else { continue }
                // A channel the animation doesn't author is the identity's part.
                let t = translations?[index] ?? [0, 0, 0]
                let r = rotations?[index] ?? [0, 0, 0, 1]
                let s = scales?[index] ?? [1, 1, 1]
                locals[joint] = Matrix4x4(translation: SIMD3(t[0], t[1], t[2]))
                    * Matrix4x4(rotation: Quaternion(vector: SIMD4(r[0], r[1], r[2], r[3])).normalized)
                    * Matrix4x4(scale: SIMD3(s[0], s[1], s[2]))
            }
        }
        return locals
    }

    private func track(_ skin: Skin, _ transforms: [Matrix4x4], skeleton: Node, timeCode: Double) {
        var mesh = skin.base
        // Blend shapes move the rest points before skinning.
        if !skin.blendShapes.isEmpty, let animation = skeletons[skin.skeleton].animation,
           let weights = Self.sample(animation.blendShapeWeights, at: timeCode, slerp: false),
           let index = mesh.streams.firstIndex(where: { $0.semantic == .position }) {
            var offsets: [Int: SIMD3<Float>] = [:]
            for (shape, channel) in skin.blendShapes {
                guard let channel, weights.indices.contains(channel), weights[channel][0] != 0 else { continue }
                let weight = weights[channel][0]
                for slot in shape.offsets.indices {
                    offsets[shape.pointIndices?[slot] ?? slot, default: .zero] += shape.offset(slot, weight: weight)
                }
            }
            for (vertex, point) in skin.pointIndices.enumerated() {
                guard let offset = offsets[point] else { continue }
                for axis in 0..<3 { mesh.streams[index].data[vertex * 3 + axis] += offset[axis] }
            }
        }
        guard let indices = mesh.stream(.jointIndices), let weights = mesh.stream(.jointWeights),
              let inverse = skin.node.worldTransform.inverted else { return }
        // Skinned points are in the skeleton's space; the mesh's node shows them from its own.
        let toNode = inverse * skeleton.worldTransform
        let width = indices.componentCount
        var blended = [Matrix4x4](repeating: .identity, count: mesh.vertexCount)
        for vertex in 0..<mesh.vertexCount {
            var sum = Matrix4x4(diagonal: .zero)
            for component in 0..<width {
                let joint = Int(indices.data[vertex * width + component])
                let weight = weights.data[vertex * width + component]
                guard weight != 0, transforms.indices.contains(joint) else { continue }
                let m = transforms[joint]
                sum = Matrix4x4(sum[0] + m[0] * weight, sum[1] + m[1] * weight, sum[2] + m[2] * weight, sum[3] + m[3] * weight)
            }
            // Weights needn't sum to 1: the blend stays in skeleton space, and the skeleton's placement applies after.
            blended[vertex] = sum * skin.geometryBind
        }
        if let index = mesh.streams.firstIndex(where: { $0.semantic == .position }) {
            for vertex in 0..<mesh.vertexCount {
                let p = toNode.transformPoint(blended[vertex].transformPoint(SIMD3(mesh.streams[index].data[vertex * 3], mesh.streams[index].data[vertex * 3 + 1],
                                                             mesh.streams[index].data[vertex * 3 + 2])))
                for axis in 0..<3 { mesh.streams[index].data[vertex * 3 + axis] = p[axis] }
            }
        }
        if let index = mesh.streams.firstIndex(where: { $0.semantic == .normal }) {
            if skin.faceNormals {
                Self.faceNormals(&mesh, index)
            } else {
                for vertex in 0..<mesh.vertexCount {
                    let placed = toNode * blended[vertex]
                    let normalMatrix = placed.inverted?.transpose ?? placed
                    let n = normalMatrix.transformDirection(SIMD3(mesh.streams[index].data[vertex * 3], mesh.streams[index].data[vertex * 3 + 1],
                                                                  mesh.streams[index].data[vertex * 3 + 2])).normalized
                    for axis in 0..<3 { mesh.streams[index].data[vertex * 3 + axis] = n[axis] }
                }
            }
        }
        mesh.bounds = BoundingBox(points: mesh.positions)
        skin.node.geometry?.source = .mesh(mesh)
    }

    /// Recomputes flat normals from each triangle's corners, keeping a degenerate triangle's.
    static func faceNormals(_ mesh: inout MeshBuffer, _ index: Int) {
        let positions = mesh.positions
        for triangle in stride(from: 0, to: positions.count - 2, by: 3) {
            let n = (positions[triangle + 1] - positions[triangle]).cross(positions[triangle + 2] - positions[triangle])
            guard n.length > 0, n.length.isFinite else { continue }
            let normal = n.normalized
            for vertex in triangle..<triangle + 3 {
                for axis in 0..<3 { mesh.streams[index].data[vertex * 3 + axis] = normal[axis] }
            }
        }
    }

    // MARK: Sampling

    static func bracket(_ times: [Double], _ timeCode: Double) -> (low: Int, high: Int, t: Double) {
        if timeCode <= times[0] { return (0, 0, 0) }
        if timeCode >= times[times.count - 1] { return (times.count - 1, times.count - 1, 0) }
        var low = 0, high = times.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if times[middle] <= timeCode { low = middle } else { high = middle }
        }
        return (low, high, (timeCode - times[low]) / (times[high] - times[low]))
    }

    static func sample(_ samples: [(time: Double, points: [SIMD3<Float>])], at timeCode: Double) -> [SIMD3<Float>] {
        let (low, high, t) = bracket(samples.map(\.time), timeCode)
        let a = samples[low].points, b = samples[high].points
        guard a.count == b.count else { return a }
        return zip(a, b).map { $0 + ($1 - $0) * Float(t) }
    }

    /// A channel's elements at `timeCode`; nil when it has neither samples nor a default.
    static func sample(_ channel: USDSkelAnimation.Channel, at timeCode: Double, slerp: Bool) -> [[Float]]? {
        let keys = channel.samples.isEmpty ? (channel.value.map { [(time: 0.0, value: $0)] } ?? []) : channel.samples
        guard !keys.isEmpty else { return nil }
        let (low, high, t) = bracket(keys.map(\.time), timeCode)
        return zip(keys[low].value, keys[high].value).map { interpolate($0, $1, Float(t), slerp: slerp, realFirst: false) }
    }

    static func interpolate(_ a: [Float], _ b: [Float], _ t: Float, slerp: Bool, realFirst: Bool) -> [Float] {
        guard t > 0 else { return a }
        guard slerp, a.count == 4, b.count == 4 else { return zip(a, b).map { $0 + ($1 - $0) * t } }
        func quaternion(_ v: [Float]) -> Quaternion {
            realFirst ? Quaternion(real: v[0], imag: SIMD3(v[1], v[2], v[3])) : Quaternion(vector: SIMD4(v[0], v[1], v[2], v[3]))
        }
        let q = Quaternion.slerp(from: quaternion(a), to: quaternion(b), t: t)
        return realFirst ? [q.real, q.imag.x, q.imag.y, q.imag.z] : [q.vector.x, q.vector.y, q.vector.z, q.vector.w]
    }
}

extension USDTransformOperation {
    /// The operation's components at `timeCode`: its samples, interpolated, or else its default.
    func components(at timeCode: Double) -> [Float] {
        guard !samples.isEmpty else { return value ?? [] }
        let (low, high, t) = USDSceneRuntime.bracket(samples.map(\.time), timeCode)
        return USDSceneRuntime.interpolate(samples[low].value, samples[high].value, Float(t), slerp: kind == .orient, realFirst: true)
    }

    var isAnimated: Bool { samples.count > 1 }
}

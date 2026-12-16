import Foundation
import SceneCore

/// A rig's joints as they're turned: each in its parent's space, and where that puts it in the skeleton's.
struct IKPose {

    private(set) var locals: [Transform]
    private(set) var places: [Transform]
    let parents: [Int?]
    private let children: [[Int]]
    /// The joints, each after the one it hangs from.
    private let order: [Int]

    init(rig: IKRig) {
        let indices = Dictionary(rig.joints.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parents = rig.joints.map { $0.parentID.flatMap { indices[$0] } }
        var children = Array(repeating: [Int](), count: parents.count)
        for (index, parent) in parents.enumerated() { if let parent { children[parent].append(index) } }
        var order = parents.indices.filter { parents[$0] == nil }
        var next = 0
        while next < order.count {
            order += children[order[next]]
            next += 1
        }
        self.parents = parents
        self.children = children
        self.order = order
        locals = rig.joints.map(\.restTransform)
        places = locals
        place(order)
    }

    private mutating func place(_ joints: [Int]) {
        for index in joints {
            guard let parent = parents[index] else { places[index] = locals[index]; continue }
            let above = places[parent], own = locals[index]
            places[index] = Transform(scale: above.scale * own.scale,
                                      rotation: (above.rotation * own.rotation).normalized,
                                      translation: above.translation + above.rotation.act(above.scale * own.translation))
        }
    }

    mutating func setLocals(_ locals: [Transform]) {
        self.locals = locals
        place(order)
    }

    /// Puts a joint elsewhere in its parent's space, and those below it with it.
    mutating func set(_ index: Int, _ local: Transform) {
        locals[index] = local
        var below = [index]
        var next = 0
        while next < below.count {
            below += children[below[next]]
            next += 1
        }
        place(below)
    }

    func firstChild(of index: Int) -> Int? { children[index].first }

    /// The joint and those above it, nearest first.
    func chain(from index: Int) -> [Int] {
        var chain = [index]
        while let parent = parents[chain[chain.count - 1]], !chain.contains(parent) { chain.append(parent) }
        return chain
    }
}

extension IKComponent.Solver {

    /// What its joints come to from where they're animated, by name: each in its parent's space.
    ///
    /// Constraints are taken in turn, over and over. For a place, each joint above swings to bring it nearer its target,
    /// nearest joint first; for a turn, the joint itself turns, then those above make up what its limits leave. Between
    /// rounds joints are drawn back toward their animated pose, less each round, so targets within reach are met.
    func solve(_ animated: [String: Transform]) -> [String: Transform] {
        let definitions = Array(rig.joints)
        let start = definitions.map { animated[$0.name] ?? $0.restTransform }
        guard !constraints.isEmpty, maxIterations > 0 else { return animated }
        var pose = IKPose(rig: rig)
        pose.setLocals(start)
        let rest = IKPose(rig: rig).places
        let animatedPlaces = pose.places
        let indices = Dictionary(definitions.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let weights = definitions.map { joints[$0.id] }

        struct Goal {
            let joint: Int
            let offset: Transform
            var position: (target: SIMD3<Float>, weight: SIMD3<Float>, mode: IKRig.Constraint.IKPositionDemand.Mode, chain: [Int])?
            var rotation: (target: Quaternion, chain: [Int])?
            /// An axis of the joint's and the point it's to look at.
            var look: (axis: SIMD3<Float>, point: SIMD3<Float>, from: Quaternion, weight: Float)?
        }

        let goals: [Goal] = constraints.compactMap { constraint in
            guard let joint = indices[constraint.jointID] else { return nil }
            var goal = Goal(joint: joint, offset: constraint.offset)
            let chain = pose.chain(from: joint)
            let held = Transform(matrix: animatedPlaces[joint].matrix * constraint.offset.matrix)
            if let demand = constraint.definition.positionDemand {
                let drawn = min(max(constraint.animationOverrideWeight.position, 0), 1)
                let target = held.translation + (constraint.target.translation - held.translation) * drawn
                let weight = demand.weight.clamped(lowerBound: .zero, upperBound: .one)
                goal.position = (held.translation + (target - held.translation) * weight, weight, demand.mode,
                                 Array(chain.dropFirst().prefix(demand.influenceDepthMaxJointCount)))
            }
            if let demand = constraint.definition.orientationDemand {
                let drawn = min(max(constraint.animationOverrideWeight.rotation, 0), 1)
                let above = Array(chain.prefix(max(demand.influenceDepthMaxJointCount, 1)))
                let weight = demand.weight.clamped(lowerBound: .zero, upperBound: .one)
                switch demand.mode {
                case .orientation:
                    let wanted = Quaternion.slerp(from: held.rotation, to: constraint.target.rotation, t: drawn)
                    let turn = (wanted * held.rotation.inverse).normalized.scaled(weight)
                    goal.rotation = ((turn * held.rotation).normalized, above)
                case .additiveLookAt(let axis), .absoluteLookAt(let axis):
                    var isAbsolute = false
                    if case .absoluteLookAt = demand.mode { isAbsolute = true }
                    goal.rotation = (held.rotation, above)
                    goal.look = (axis.normalized, constraint.lookAtTargetPosition,
                                 isAbsolute ? rest[joint].rotation : animatedPlaces[joint].rotation,
                                 drawn * (weight.x + weight.y + weight.z) / 3)
                }
            }
            return goal
        }

        /// Turns a joint by a rotation of the skeleton's space, as far as its stiffness and limits let it.
        func turn(_ index: Int, by rotation: Quaternion) {
            let definition = definitions[index]
            guard definition.active else { return }
            let place = pose.places[index].rotation
            // The turn in the joint's own axes, where its stiffness is told.
            var own = (place.inverse * rotation * place).normalized
            if let stiffness = weights[index]?.rotationStiffness, stiffness != .zero {
                own = own.scaled(SIMD3<Float>.one / (SIMD3<Float>.one + stiffness.clamped(lowerBound: .zero, upperBound: [1e6, 1e6, 1e6])))
            }
            var local = pose.locals[index]
            local.rotation = (local.rotation * own).normalized
            if let limits = definition.limits {
                let limited = limits.limited((definition.restTransform.rotation.inverse * local.rotation).normalized)
                let weight = min(max(limits.weight * rig.globalLimitsWeight, 0), 1)
                local.rotation = .slerp(from: local.rotation,
                                        to: (definition.restTransform.rotation * limited).normalized, t: weight)
            }
            pose.set(index, local)
        }

        func end(_ goal: Goal) -> SIMD3<Float> {
            let place = pose.places[goal.joint]
            return place.translation + place.rotation.act(place.scale * goal.offset.translation)
        }

        for round in 0..<maxIterations {
            var furthest: Float = 0
            for goal in goals {
                if let (target, weight, mode, chain) = goal.position {
                    func wanted(_ at: SIMD3<Float>) -> SIMD3<Float> { target.replacing(with: at, where: weight .<= 0) }
                    let from = end(goal)
                    switch mode {
                    case .reach:
                        furthest = max(furthest, (wanted(from) - from).length)
                        if chain.isEmpty, pose.parents[goal.joint] == nil {
                            // A joint nothing holds moves there.
                            var local = pose.locals[goal.joint]
                            local.translation += wanted(from) - from
                            pose.set(goal.joint, local)
                        }
                        // An offset from the joint swings with the joint itself.
                        let swings = goal.offset.translation.length > 1e-5 && goal.rotation == nil ? [goal.joint] + chain : chain
                        for joint in swings {
                            let pivot = pose.places[joint].translation
                            let at = end(goal)
                            let a = at - pivot, b = wanted(at) - pivot
                            guard (wanted(at) - at).length > 1e-6, a.length > 1e-6, b.length > 1e-6 else { continue }
                            if a.normalized.cross(b.normalized).length < 1e-4, round == 0, abs(a.length - b.length) > 1e-4 {
                                // Straight toward or away from its target nothing swings it nearer: a nudge aside lets it bend.
                                let aside = abs(a.normalized.x) < 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 0, 1)
                                turn(joint, by: Quaternion(angle: 0.1, around: a.cross(aside).normalized))
                                continue
                            }
                            turn(joint, by: Quaternion(turning: a.normalized, to: b.normalized))
                        }
                    case .poleVector:
                        // The joint above turns about the line from itself to the joint below, which it leaves where it is.
                        guard let above = pose.parents[goal.joint], let below = pose.firstChild(of: goal.joint) else { continue }
                        let a = pose.places[above].translation, c = pose.places[below].translation
                        let axis = (c - a).normalized
                        guard (c - a).length > 1e-5 else { continue }
                        let bend = (from - a) - axis * (from - a).dot(axis)
                        let toward = (wanted(from) - a) - axis * (wanted(from) - a).dot(axis)
                        guard bend.length > 1e-5, toward.length > 1e-5 else { continue }
                        let angle = atan2(bend.cross(toward).dot(axis), bend.dot(toward))
                        furthest = max(furthest, abs(angle))
                        turn(above, by: Quaternion(angle: angle, around: axis))
                    }
                }
                if let rotation = goal.rotation {
                    var target = rotation.target
                    if let look = goal.look {
                        let eye = end(goal)
                        let direction = look.point - eye
                        if direction.length > 1e-6 {
                            let along = look.from.act(look.axis)
                            let looking = (Quaternion(turning: along, to: direction.normalized) * look.from).normalized
                            target = .slerp(from: rotation.target, to: looking, t: look.weight)
                        }
                    }
                    for joint in rotation.chain {
                        let left = (target * (pose.places[goal.joint].rotation * goal.offset.rotation).normalized.inverse).normalized
                        guard left.turnAngle > 1e-5 else { break }
                        furthest = max(furthest, left.turnAngle)
                        turn(joint, by: left)
                    }
                }
            }
            if furthest < 1e-4 { break }
            // What's left of the draw back to the animated pose: none by the last round.
            let hold = 0.1 * (1 - Float(round + 1) / Float(maxIterations)) * globalFkWeight
            guard hold > 0, round + 1 < maxIterations else { continue }
            var locals = pose.locals
            for index in locals.indices where definitions[index].active {
                guard let weight = weights[index]?.fkWeightPerAxis, weight != .zero else { continue }
                let back = (locals[index].rotation.inverse * start[index].rotation).normalized
                locals[index].rotation = (locals[index].rotation * back.scaled(weight * hold)).normalized
            }
            pose.setLocals(locals)
        }

        var result = animated
        for (index, definition) in definitions.enumerated() where animated[definition.name] != nil {
            result[definition.name] = pose.locals[index]
        }
        return result
    }
}

extension IKRig.Joint.LimitsDefinition {

    /// A turn from rest kept within its angles: the twist about the bone, then the bend about the other two axes.
    func limited(_ rotation: Quaternion) -> Quaternion {
        let bone = boneAxis == .x ? 0 : boneAxis == .y ? 1 : 2
        let q = rotation.vector.w < 0 ? Quaternion(vector: -rotation.vector) : rotation
        var axis = SIMD3<Float>.zero
        axis[bone] = 1
        let twistAngle = 2 * atan2(q.vector[bone], q.vector.w)
        let twist = Quaternion(angle: twistAngle, around: axis)
        var bend = (q * twist.inverse).normalized.turnVector
        for index in 0..<3 where index != bone {
            bend[index] = min(max(bend[index], minimumAngles[index]), maximumAngles[index])
        }
        bend[bone] = 0
        let twisted = min(max(twistAngle, minimumAngles[bone]), maximumAngles[bone])
        return (Quaternion(turnVector: bend) * Quaternion(angle: twisted, around: axis)).normalized
    }
}

extension Quaternion {

    /// The turn as an axis as long as its angle, the short way round.
    var turnVector: SIMD3<Float> {
        let q = vector.w < 0 ? -vector : vector
        let axis = SIMD3(q.x, q.y, q.z)
        let length = axis.length
        guard length > 1e-9 else { return .zero }
        return axis * (2 * atan2(length, q.w) / length)
    }

    var turnAngle: Float { turnVector.length }

    init(turnVector: SIMD3<Float>) {
        let angle = turnVector.length
        self = angle > 1e-9 ? Quaternion(angle: angle, around: turnVector / angle) : .identity
    }

    /// Part of the turn about each axis.
    func scaled(_ amount: SIMD3<Float>) -> Quaternion { Quaternion(turnVector: turnVector * amount) }
}

extension Entity {

    /// Its poses as its inverse kinematics has them.
    func solvedPoses(_ poses: SkeletalPoseSet) -> SkeletalPoseSet {
        guard let component = components[IKComponent.self], !component.solvers.isEmpty else { return poses }
        var solved = poses
        for pose in poses {
            var joints = Dictionary(zip(pose.jointNames, pose.jointTransforms), uniquingKeysWith: { first, _ in first })
            for solver in component.solvers where solver.joints.contains(where: { joints[$0.name] != nil }) {
                joints = solver.solve(joints)
            }
            var changed = pose
            for (name, transform) in joints { changed[name] = transform }
            solved.set(changed)
        }
        return solved
    }
}

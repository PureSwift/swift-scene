import SceneCore

/// Turns a camera node about a target: dragging orbits, a wheel or pinch zooms.
///
/// ```swift
/// var orbit = OrbitCamera(framing: scene.rootNode)
/// orbit.apply(to: cameraNode)
/// // On a drag:
/// orbit.drag(dx: dx, dy: dy)
/// orbit.apply(to: cameraNode)
/// ```
public struct OrbitCamera: Equatable, Sendable {

    /// The point the camera looks at and turns about.
    public var target: SIMD3<Float>

    /// About y, in radians.
    public var yaw: Float

    /// Above the target's horizon, in radians.
    public var pitch: Float

    /// From the target to the camera.
    public var distance: Float

    /// Radians a point of drag.
    public var sensitivity: Float

    public init(target: SIMD3<Float> = .zero, yaw: Float = 0.6, pitch: Float = 0.45, distance: Float = 5,
                sensitivity: Float = 0.01) {
        self.target = target
        self.yaw = yaw
        self.pitch = pitch
        self.distance = distance
        self.sensitivity = sensitivity
    }

    /// An orbit framing the geometry of a node and the nodes below it, or the default orbit if there's none.
    public init(framing node: Node) {
        let bounds = node.hierarchyBoundingBox
        guard !bounds.isEmpty else {
            self.init()
            return
        }
        let sphere = bounds.boundingSphere
        self.init(target: sphere.center, yaw: 0, pitch: 0.2, distance: max(sphere.radius, 0.01) * 2.8)
    }

    /// Turns about the target: a drag right turns the camera left around it, a drag down raises it.
    public mutating func drag(dx: Float, dy: Float) {
        yaw -= dx * sensitivity
        pitch = min(max(pitch + dy * sensitivity, -1.5), 1.5)
    }

    /// Changes the look direction while keeping the camera's eye fixed.
    public mutating func look(dx: Float, dy: Float) {
        let eye = target + offset * distance
        drag(dx: dx, dy: dy)
        target = eye - offset * distance
    }

    /// Moves the target, and the camera with it, along the camera's own axes, at `distance` a second.
    public mutating func move(forward: Float, right: Float, up: Float, seconds: Float) {
        let forwardAxis = -offset
        let rightAxis = forwardAxis.cross(SIMD3(0, 1, 0)).normalized
        let movement = forwardAxis * forward + rightAxis * right + SIMD3(0, up, 0)
        target += movement * seconds * max(distance, 0.1)
    }

    /// Moves nearer for a positive amount and away for a negative one, by a tenth for each step.
    public mutating func zoom(_ amount: Float) {
        distance = min(max(distance * Elementary.pow(0.9, amount), 0.0001), 1e9)
    }

    /// The unit direction from the target to the camera.
    public var offset: SIMD3<Float> {
        SIMD3(
            Elementary.cos(pitch) * Elementary.sin(yaw),
            Elementary.sin(pitch),
            Elementary.cos(pitch) * Elementary.cos(yaw)
        )
    }

    /// Where the camera is.
    public var position: SIMD3<Float> { target + offset * distance }

    /// Places a camera node on the orbit, looking at the target.
    public func apply(to node: Node) {
        node.position = position
        node.look(at: target)
    }
}

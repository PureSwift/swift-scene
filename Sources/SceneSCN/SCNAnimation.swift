import Foundation

/// An animation a player plays, as SceneKit's `SCNAnimation`. So far these come from files: a USD stage's time samples
/// and skinning, which `SCNScene(url:)` puts on the first node it reads.
public final class SCNAnimation: NSObject {

    /// Seconds one pass takes.
    public var duration: TimeInterval

    /// How many passes play; `.infinity` plays until stopped. 0 plays one, as SceneKit's.
    public var repeatCount: CGFloat = .infinity

    /// Whether the nodes go back to their first pose once the passes end.
    public var isRemovedOnCompletion = true

    /// Kept, not used: swift-scene doesn't blend poses yet, so animations start and stop at once.
    public var blendInDuration: TimeInterval = 0

    /// Kept, not used; see `blendInDuration`.
    public var blendOutDuration: TimeInterval = 0

    /// Whether each pass plays back after it plays forward.
    public var autoreverses = false

    /// Poses the nodes at a time into a pass.
    let pose: (TimeInterval) -> Void

    init(duration: TimeInterval, pose: @escaping (TimeInterval) -> Void) {
        self.duration = duration
        self.pose = pose
        super.init()
    }
}

/// Plays an animation on the node it's added to, as SceneKit's `SCNAnimationPlayer`. Its scene moves it on.
public final class SCNAnimationPlayer: NSObject {

    public let animation: SCNAnimation

    /// How fast it plays: 1 is the animation's own pace.
    public var speed: CGFloat = 1

    /// Kept, not used; see `SCNAnimation.blendInDuration`.
    public var blendFactor: CGFloat = 1

    /// A paused player holds where it is.
    public var paused = false

    public private(set) var isPlaying = false

    /// Seconds since `play()`, at the player's speed.
    private var elapsed: TimeInterval = 0

    public init(animation: SCNAnimation) {
        self.animation = animation
        super.init()
    }

    /// Plays from the start.
    public func play() {
        elapsed = 0
        isPlaying = true
        animation.pose(0)
    }

    /// Stops, and puts the nodes back in their first pose.
    public func stop() {
        isPlaying = false
        elapsed = 0
        animation.pose(0)
    }

    /// Stops; see `blendOutDuration` on what the duration does.
    public func stop(withBlendOutDuration duration: TimeInterval) {
        stop()
    }

    func advance(by seconds: TimeInterval) {
        guard isPlaying, !paused, animation.duration > 0 else { return }
        elapsed += seconds * Double(speed)
        let passes = animation.repeatCount == 0 ? 1 : Double(animation.repeatCount)
        let pass = animation.duration * (animation.autoreverses ? 2 : 1)
        if passes.isFinite, elapsed >= pass * passes {
            isPlaying = false
            animation.pose(animation.isRemovedOnCompletion ? 0 : (animation.autoreverses ? 0 : animation.duration))
            return
        }
        var time = elapsed.truncatingRemainder(dividingBy: pass)
        if animation.autoreverses, time > animation.duration { time = pass - time }
        animation.pose(time)
    }
}

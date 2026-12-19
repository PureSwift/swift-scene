#if (canImport(CoreMedia) && canImport(Darwin))
public import CoreMedia
import Foundation
import SceneCore

// Clocks to play by, where there's CoreMedia to have them.

extension Scene {

    /// The scene's time, which each update moves on.
    public var timebase: CMTimebase {
        if let sceneTimebase { return sceneTimebase }
        var made: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &made)
        guard let made else { preconditionFailure("There's no memory for a timebase") }
        sceneTimebase = made
        moveTimebase()
        return made
    }

    /// Brings the timebase, if anything's asked for it, up to the scene's time.
    func moveTimebase() {
        sceneTimebase.map { _ = CMTimebaseSetTime($0, time: CMTime(seconds: runTime, preferredTimescale: 1_000_000_000)) }
    }
}

/// Measures steps of a clock that isn't the scene's.
struct ClockSteps {
    let clock: CMClockOrTimebase
    private var last: TimeInterval

    init(_ clock: CMClockOrTimebase) {
        self.clock = clock
        last = CMSyncGetTime(clock).seconds
    }

    /// How long it is since it was last asked.
    mutating func step() -> TimeInterval {
        let now = CMSyncGetTime(clock).seconds
        defer { last = now }
        return max(now - last, 0)
    }
}

extension AnimationPlaybackController {

    /// What it plays by: the scene's timebase unless it's given another.
    public var clock: CMClockOrTimebase {
        get { ownClock?.clock ?? entity?.defaultAnimationClock ?? CMClockGetHostTimeClock() }
        set { ownClock = newValue === entity?.scene?.sceneTimebase ? nil : ClockSteps(newValue) }
    }
}

extension Entity {

    /// What its animations play by, and those of what's below it without one of their own: the scene's timebase, unless
    /// it's given another.
    public var defaultAnimationClock: CMClockOrTimebase {
        get {
            if let chosen = chosenAnimationClock { return chosen }
            return scene?.timebase ?? CMClockGetHostTimeClock()
        }
        set { components.set(AnimationClockComponent(clock: newValue)) }
    }

    /// The clock given to it, or to the nearest above it.
    var chosenAnimationClock: CMClockOrTimebase? {
        components[AnimationClockComponent.self]?.clock ?? parent?.chosenAnimationClock
    }

    /// Plays an animation by a clock of its own.
    @discardableResult
    public func playAnimation(_ animation: AnimationResource, transitionDuration: TimeInterval = 0, blendLayerOffset: Int = 0,
                              separateAnimatedValue: Bool = false, startsPaused: Bool = false, clock: CMClockOrTimebase?,
                              handoffType: AnimationHandoffType = .default) -> AnimationPlaybackController {
        let controller = playAnimation(animation, transitionDuration: transitionDuration, blendLayerOffset: blendLayerOffset,
                                       separateAnimatedValue: separateAnimatedValue, startsPaused: startsPaused, handoffType: handoffType)
        if let clock { controller.clock = clock }
        return controller
    }

    @discardableResult
    public func playAnimation(_ animation: AnimationResource, transitionDuration: TimeInterval = 0, blendLayerOffset: Int = 0,
                              separateAnimatedValue: Bool = false, startsPaused: Bool = false,
                              clock: CMClockOrTimebase?) -> AnimationPlaybackController {
        playAnimation(animation, transitionDuration: transitionDuration, blendLayerOffset: blendLayerOffset,
                      separateAnimatedValue: separateAnimatedValue, startsPaused: startsPaused, clock: clock, handoffType: .default)
    }
}

/// An entity's clock, kept as a component so that copies have it.
struct AnimationClockComponent: Component {
    var clock: CMClockOrTimebase
}
#endif

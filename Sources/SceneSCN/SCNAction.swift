import Foundation
import SceneCore
import SceneGraph

/// How an action's progress runs over its duration, as SceneKit's.
public enum SCNActionTimingMode: Int, Sendable {
    case linear
    case easeIn
    case easeOut
    case easeInEaseOut

    var sceneGraphMode: Action.TimingMode {
        switch self {
        case .linear: .linear
        case .easeIn: .easeIn
        case .easeOut: .easeOut
        case .easeInEaseOut: .easeInEaseOut
        }
    }
}

/// A curve over an action's progress, from 0 to 1.
public typealias SCNActionTimingFunction = (Float) -> Float

/// A change to a node over time, as SceneKit's `SCNAction`: a move, a turn, a fade, a sequence of actions…
///
/// An action is a description: running it on a node makes a SceneGraph action for that node, so one action can run on
/// any number of nodes, and changing it afterwards changes none that already run. The scene moves actions on each
/// update, before constraints.
///
/// What swift-scene does differently:
/// - `timingFunction` is kept but not used; `timingMode` is.
/// - A sequence's or group's own `timingMode` doesn't reshape its children's.
public final class SCNAction: NSObject, NSCopying {

    enum Kind {
        /// A SceneGraph action that needs no node of SceneKit's.
        case graph(Action)
        case sequence([SCNAction])
        case group([SCNAction])
        case repeatCount(SCNAction, Int)
        case forever(SCNAction)
        case removeFromParentNode
        case run((SCNNode) -> Void)
        case custom((SCNNode, CGFloat) -> Void)
    }

    let kind: Kind

    /// Seconds the action takes. A sequence's is its actions' sum, a group's its longest; a repeat forever's infinite.
    public var duration: TimeInterval

    public var timingMode: SCNActionTimingMode = .linear

    /// Kept, not used; see the type's notes.
    public var timingFunction: SCNActionTimingFunction?

    /// How fast it runs: 2 is twice as fast; 0 holds it still.
    public var speed: CGFloat = 1

    /// Whether it runs as `reversed()` made it.
    private var isReversed = false

    init(_ kind: Kind, duration: TimeInterval = 0) {
        self.kind = kind
        self.duration = max(duration, 0)
        super.init()
    }

    private convenience init(_ action: Action) {
        self.init(.graph(action), duration: action.duration.timeInterval)
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNAction(kind, duration: duration)
        copy.timingMode = timingMode
        copy.timingFunction = timingFunction
        copy.speed = speed
        copy.isReversed = isReversed
        return copy
    }

    // MARK: Moving

    public class func move(by delta: SCNVector3, duration: TimeInterval) -> SCNAction {
        SCNAction(.move(by: SIMD3(delta), duration: .seconds(duration)))
    }

    public class func moveBy(x: CGFloat, y: CGFloat, z: CGFloat, duration: TimeInterval) -> SCNAction {
        SCNAction(.move(by: SIMD3(Float(x), Float(y), Float(z)), duration: .seconds(duration)))
    }

    public class func move(to location: SCNVector3, duration: TimeInterval) -> SCNAction {
        SCNAction(.move(to: SIMD3(location), duration: .seconds(duration)))
    }

    // MARK: Turning

    /// Turns by angles in radians about x, y and z, as SceneKit's Euler angles.
    public class func rotateBy(x: CGFloat, y: CGFloat, z: CGFloat, duration: TimeInterval) -> SCNAction {
        SCNAction(.rotate(byEulerAngles: SIMD3(Float(x), Float(y), Float(z)), duration: .seconds(duration)))
    }

    public class func rotateTo(x: CGFloat, y: CGFloat, z: CGFloat, duration: TimeInterval) -> SCNAction {
        rotateTo(x: x, y: y, z: z, duration: duration, usesShortestUnitArc: false)
    }

    /// Turns to Euler angles; by the shorter way round, if `usesShortestUnitArc`.
    public class func rotateTo(x: CGFloat, y: CGFloat, z: CGFloat, duration: TimeInterval, usesShortestUnitArc: Bool) -> SCNAction {
        SCNAction(.rotate(toEulerAngles: SIMD3(Float(x), Float(y), Float(z)), duration: .seconds(duration),
                          shortestUnitArc: usesShortestUnitArc))
    }

    public class func rotate(by angle: CGFloat, around axis: SCNVector3, duration: TimeInterval) -> SCNAction {
        SCNAction(.rotate(by: Float(angle), around: SIMD3(axis), duration: .seconds(duration)))
    }

    /// Turns to an axis (x, y, z) and an angle in radians (w).
    public class func rotate(toAxisAngle axisAngle: SCNVector4, duration: TimeInterval) -> SCNAction {
        let value = SIMD4<Float>(axisAngle)
        return SCNAction(.rotate(toAngle: value.w, around: SIMD3(value.x, value.y, value.z), duration: .seconds(duration)))
    }

    // MARK: Scaling and fading

    public class func scale(by scale: CGFloat, duration: TimeInterval) -> SCNAction {
        SCNAction(.scale(by: Float(scale), duration: .seconds(duration)))
    }

    public class func scale(to scale: CGFloat, duration: TimeInterval) -> SCNAction {
        SCNAction(.scale(to: Float(scale), duration: .seconds(duration)))
    }

    public class func fadeIn(duration: TimeInterval) -> SCNAction {
        SCNAction(.fadeIn(duration: .seconds(duration)))
    }

    public class func fadeOut(duration: TimeInterval) -> SCNAction {
        SCNAction(.fadeOut(duration: .seconds(duration)))
    }

    /// Adds to the opacity.
    public class func fadeOpacity(by factor: CGFloat, duration: TimeInterval) -> SCNAction {
        SCNAction(.fadeOpacity(by: Float(factor), duration: .seconds(duration)))
    }

    public class func fadeOpacity(to opacity: CGFloat, duration: TimeInterval) -> SCNAction {
        SCNAction(.fadeOpacity(to: Float(opacity), duration: .seconds(duration)))
    }

    public class func hide() -> SCNAction {
        SCNAction(.hide)
    }

    public class func unhide() -> SCNAction {
        SCNAction(.unhide)
    }

    // MARK: Waiting

    public class func wait(duration: TimeInterval) -> SCNAction {
        SCNAction(.wait(duration: .seconds(duration)))
    }

    /// Waits the duration, give or take up to half the range, chosen once for the action.
    public class func wait(duration: TimeInterval, withRange durationRange: TimeInterval) -> SCNAction {
        SCNAction(.wait(duration: .seconds(duration), withRange: .seconds(durationRange)))
    }

    // MARK: Combining

    /// Runs the actions one after another.
    public class func sequence(_ actions: [SCNAction]) -> SCNAction {
        SCNAction(.sequence(actions), duration: actions.reduce(0) { $0 + $1.scaledDuration })
    }

    /// Runs the actions all at once, until the last is done.
    public class func group(_ actions: [SCNAction]) -> SCNAction {
        SCNAction(.group(actions), duration: actions.map(\.scaledDuration).max() ?? 0)
    }

    public class func `repeat`(_ action: SCNAction, count: Int) -> SCNAction {
        SCNAction(.repeatCount(action, count), duration: action.scaledDuration * Double(max(count, 0)))
    }

    public class func repeatForever(_ action: SCNAction) -> SCNAction {
        SCNAction(.forever(action), duration: .infinity)
    }

    // MARK: Nodes and code

    public class func removeFromParentNode() -> SCNAction {
        SCNAction(.removeFromParentNode)
    }

    /// Calls the block with the node, at once.
    public class func run(_ block: @escaping (SCNNode) -> Void) -> SCNAction {
        SCNAction(.run(block))
    }

    /// Calls the block with the node at once. swift-scene runs actions as the scene updates, so the queue isn't used.
    public class func run(_ block: @escaping (SCNNode) -> Void, queue: DispatchQueue) -> SCNAction {
        SCNAction(.run(block))
    }

    /// Calls the block every update for the duration, with the node and the seconds elapsed.
    public class func customAction(duration seconds: TimeInterval, action block: @escaping (SCNNode, CGFloat) -> Void) -> SCNAction {
        SCNAction(.custom(block), duration: seconds)
    }

    /// The action that undoes this one, as far as one can: moves, turns, scales and fades by an amount run back, a
    /// sequence runs its actions reversed and the other way round, hiding unhides, and the rest runs as it is.
    public func reversed() -> SCNAction {
        let reversed = copy() as! SCNAction
        reversed.isReversed.toggle()
        return reversed
    }

    // MARK: Running

    /// The duration at the action's own speed.
    private var scaledDuration: TimeInterval {
        speed > 0 ? duration / Double(speed) : .infinity
    }

    /// The SceneGraph action this one is for `node`.
    func sceneGraphAction(for node: SCNNode) -> Action {
        var action: Action
        switch kind {
        case .graph(let graph):
            action = graph
            action.duration = .seconds(duration)
        case .sequence(let actions):
            action = .sequence(actions.map { $0.sceneGraphAction(for: node) })
        case .group(let actions):
            action = .group(actions.map { $0.sceneGraphAction(for: node) })
        case .repeatCount(let inner, let count):
            action = .repeat(inner.sceneGraphAction(for: node), count: count)
        case .forever(let inner):
            action = .repeatForever(inner.sceneGraphAction(for: node))
        case .removeFromParentNode:
            // Through the SceneKit node, so its tree keeps in step.
            action = .run { [weak node] _ in node?.removeFromParentNode() }
        case .run(let block):
            action = .run { [weak node] _ in
                if let node { block(node) }
            }
        case .custom(let block):
            action = .customAction(duration: .seconds(duration)) { [weak node] _, elapsed in
                if let node { block(node, CGFloat(elapsed.timeInterval)) }
            }
        }
        action = action.timingMode(timingMode.sceneGraphMode).speed(Double(speed))
        return isReversed ? action.reversed() : action
    }
}

// MARK: - Running on nodes

/// What runs actions, as SceneKit's `SCNActionable`.
public protocol SCNActionable: AnyObject {

    func runAction(_ action: SCNAction)

    func runAction(_ action: SCNAction, completionHandler block: (() -> Void)?)

    func runAction(_ action: SCNAction, forKey key: String?)

    func runAction(_ action: SCNAction, forKey key: String?, completionHandler block: (() -> Void)?)

    var hasActions: Bool { get }

    func action(forKey key: String) -> SCNAction?

    func removeAction(forKey key: String)

    func removeAllActions()

    var actionKeys: [String] { get }
}

extension SCNNode: SCNActionable {

    public func runAction(_ action: SCNAction) {
        runAction(action, forKey: nil, completionHandler: nil)
    }

    public func runAction(_ action: SCNAction, completionHandler block: (() -> Void)?) {
        runAction(action, forKey: nil, completionHandler: block)
    }

    public func runAction(_ action: SCNAction, forKey key: String?) {
        runAction(action, forKey: key, completionHandler: nil)
    }

    /// Runs the action; one with the key of one already running replaces it. The completion runs once it ends.
    public func runAction(_ action: SCNAction, forKey key: String?, completionHandler block: (() -> Void)?) {
        if let key { keyedActions[key] = action }
        sceneGraphNode.runAction(action.sceneGraphAction(for: self), forKey: key, completion: block)
    }

    public var hasActions: Bool {
        sceneGraphNode.hasActions
    }

    public func action(forKey key: String) -> SCNAction? {
        guard sceneGraphNode.actionKeys.contains(key) else {
            keyedActions[key] = nil
            return nil
        }
        return keyedActions[key]
    }

    public func removeAction(forKey key: String) {
        keyedActions[key] = nil
        sceneGraphNode.removeAction(forKey: key)
    }

    public func removeAllActions() {
        keyedActions.removeAll()
        sceneGraphNode.removeAllActions()
    }

    public var actionKeys: [String] {
        sceneGraphNode.actionKeys
    }
}

extension Duration {

    /// The duration in seconds.
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) * 1e-18
    }
}

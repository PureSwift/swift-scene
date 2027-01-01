import Foundation
import SceneCore
import SceneGraph

/// Groups changes to a scene, as SceneKit's `SCNTransaction`, and animates them.
///
/// Inside `begin()` and `commit()`, with a duration above zero, setting a node's position, orientation (also through
/// `rotation`, `eulerAngles` and their `simd` forms), scale or opacity moves it there over the duration as its scene
/// updates. The node reads back the value set at once; the SceneGraph node, which is drawn, holds where it has got to.
/// The completion block runs once every animation the transaction started has ended, or at `commit()` if it started none.
/// Each thread has its own transactions, as in SceneKit.
///
/// What swift-scene does differently:
/// - Only those node properties animate; materials, lights, cameras and transforms set as a matrix change at once.
/// - Animations run linearly: `animationTimingFunction` is kept but not used.
/// - The implicit transaction, whose settings apply outside `begin()`, ends only at `flush()`.
public final class SCNTransaction: NSObject {

    /// One level of transactions.
    final class Frame {
        var animationDuration: TimeInterval
        var disableActions = false
        var completionBlock: (() -> Void)?
        var timingFunction: Any?
        var values: [String: Any] = [:]
        /// Animations started inside and not yet ended.
        private var pending = 0
        private var committed = false

        init(animationDuration: TimeInterval) {
            self.animationDuration = animationDuration
        }

        func retain() {
            pending += 1
        }

        func release() {
            pending -= 1
            finishIfDone()
        }

        func commit() {
            committed = true
            finishIfDone()
        }

        private func finishIfDone() {
            guard committed, pending <= 0, let block = completionBlock else { return }
            completionBlock = nil
            block()
        }
    }

    /// A thread's transactions.
    private final class Stack {
        var frames: [Frame] = []
        /// The transaction outside `begin()`: changes in it happen at once unless its duration is set.
        var implicitFrame = Frame(animationDuration: 0)
    }

    private static let threadKey = "SceneSCN.SCNTransaction"

    private static let userLock = NSRecursiveLock()

    /// The calling thread's transactions, as SceneKit keeps them.
    private static var threadStack: Stack {
        let dictionary = Thread.current.threadDictionary
        if let stack = dictionary[threadKey] as? Stack { return stack }
        let stack = Stack()
        dictionary[threadKey] = stack
        return stack
    }

    private static var stack: [Frame] {
        get { threadStack.frames }
        set { threadStack.frames = newValue }
    }

    private static var implicitFrame: Frame {
        get { threadStack.implicitFrame }
        set { threadStack.implicitFrame = newValue }
    }

    private static var current: Frame {
        stack.last ?? implicitFrame
    }

    /// Reads or changes the calling thread's transactions; one thread's are its own, so no lock is needed.
    private static func withStack<R>(_ body: () -> R) -> R {
        body()
    }

    // MARK: Beginning and ending

    /// Starts a transaction inside the current one, animating over a quarter of a second unless told otherwise.
    public class func begin() {
        withStack { stack.append(Frame(animationDuration: 0.25)) }
    }

    /// Ends the innermost transaction. Its completion runs once its animations end.
    public class func commit() {
        let frame: Frame? = withStack { stack.popLast() }
        frame?.commit()
    }

    /// Ends the implicit transaction, running its completion if no animation keeps it waiting, and starts another.
    public class func flush() {
        let frame: Frame = withStack {
            let ended = implicitFrame
            implicitFrame = Frame(animationDuration: 0)
            return ended
        }
        frame.commit()
    }

    public class func lock() {
        userLock.lock()
    }

    public class func unlock() {
        userLock.unlock()
    }

    // MARK: Settings of the current transaction

    /// Seconds the current transaction's changes take.
    public class var animationDuration: TimeInterval {
        get { withStack { current.animationDuration } }
        set { withStack { current.animationDuration = max(newValue, 0) } }
    }

    /// Kept, not used; see the type's notes.
    public class var animationTimingFunction: Any? {
        get { withStack { current.timingFunction } }
        set { withStack { current.timingFunction = newValue } }
    }

    /// Whether the current transaction's changes happen at once, unanimated.
    public class var disableActions: Bool {
        get { withStack { current.disableActions } }
        set { withStack { current.disableActions = newValue } }
    }

    public class var completionBlock: (() -> Void)? {
        get { withStack { current.completionBlock } }
        set { withStack { current.completionBlock = newValue } }
    }

    // A value of the caller's own on the current transaction. NSObject's key-value coding has these on the class
    // object where the Objective-C runtime is.
    #if canImport(ObjectiveC)
    public override class func setValue(_ value: Any?, forKey key: String) {
        withStack { current.values[key] = value }
    }

    public override class func value(forKey key: String) -> Any? {
        withStack { current.values[key] }
    }
    #else
    public class func setValue(_ value: Any?, forKey key: String) {
        withStack { current.values[key] = value }
    }

    public class func value(forKey key: String) -> Any? {
        withStack { current.values[key] }
    }
    #endif

    // MARK: Animating

    /// The duration a change made now animates over, and the transactions it keeps waiting; nil if it happens at once.
    static func animation() -> (duration: TimeInterval, frames: [Frame])? {
        withStack {
            let frame = current
            guard frame.animationDuration > 0, !frame.disableActions else { return nil }
            let frames = stack.isEmpty ? [implicitFrame] : stack
            frames.forEach { $0.retain() }
            return (frame.animationDuration, frames)
        }
    }
}

// MARK: - Implicit animations on nodes

/// A node property a transaction animates.
enum SCNAnimatedProperty: Hashable {
    case position
    case orientation
    case scale
    case opacity
}

/// A value of one of those properties.
enum SCNAnimatedValue {
    case position(SIMD3<Float>)
    /// An orientation, and the Euler angles it was set as, if it was.
    case orientation(Quaternion, eulerAngles: SIMD3<Float>?)
    case scale(SIMD3<Float>)
    case opacity(Float)

    var property: SCNAnimatedProperty {
        switch self {
        case .position: .position
        case .orientation: .orientation
        case .scale: .scale
        case .opacity: .opacity
        }
    }

    /// The property's value on a SceneGraph node.
    static func current(_ property: SCNAnimatedProperty, of node: Node) -> SCNAnimatedValue {
        switch property {
        case .position: .position(node.position)
        case .orientation: .orientation(node.orientation, eulerAngles: nil)
        case .scale: .scale(node.scale)
        case .opacity: .opacity(node.opacity)
        }
    }

    /// Sets the property on a SceneGraph node.
    func apply(to node: Node) {
        switch self {
        case .position(let value): node.position = value
        case .orientation(_, let euler?): node.eulerAngles = euler
        case .orientation(let value, nil): node.orientation = value
        case .scale(let value): node.scale = value
        case .opacity(let value): node.opacity = value
        }
    }

    /// `self` moved `t` of the way to `end`, which is of the same property.
    func interpolated(to end: SCNAnimatedValue, _ t: Float) -> SCNAnimatedValue {
        switch (self, end) {
        case (.position(let a), .position(let b)): .position(a + (b - a) * t)
        case (.orientation(let a, _), .orientation(let b, _)): .orientation(.slerp(from: a, to: b, t: t), eulerAngles: nil)
        case (.scale(let a), .scale(let b)): .scale(a + (b - a) * t)
        case (.opacity(let a), .opacity(let b)): .opacity(a + (b - a) * t)
        default: end
        }
    }
}

/// A node property moving to a value a transaction set.
final class SCNImplicitAnimation {

    let from: SCNAnimatedValue
    let to: SCNAnimatedValue
    let duration: TimeInterval
    private let frames: [SCNTransaction.Frame]
    private var elapsed: TimeInterval = 0
    private var ended = false

    init(from: SCNAnimatedValue, to: SCNAnimatedValue, duration: TimeInterval, frames: [SCNTransaction.Frame]) {
        self.from = from
        self.to = to
        self.duration = duration
        self.frames = frames
    }

    /// Moves on by `seconds` and poses the node; true once it has reached the end.
    func advance(by seconds: TimeInterval, node: Node) -> Bool {
        elapsed += seconds
        let t = duration > 0 ? Float(min(elapsed / duration, 1)) : 1
        (t >= 1 ? to : from.interpolated(to: to, t)).apply(to: node)
        return t >= 1
    }

    /// Lets the transactions it kept waiting go on; once only.
    func end() {
        guard !ended else { return }
        ended = true
        // Innermost first, so an inner transaction's completion runs before its outer one's.
        frames.reversed().forEach { $0.release() }
    }
}

extension SCNNode {

    /// Sets a property: at once, or, inside an animating transaction, over its duration.
    func setAnimated(_ value: SCNAnimatedValue) {
        guard !isPresentation else { return }
        let property = value.property
        let replaced = implicitAnimations.removeValue(forKey: property)
        guard let (duration, frames) = SCNTransaction.animation() else {
            value.apply(to: sceneGraphNode)
            replaced?.end()
            return
        }
        // From where the node is drawn, so a change to a moving property carries on from there.
        let from = SCNAnimatedValue.current(property, of: sceneGraphNode)
        implicitAnimations[property] = SCNImplicitAnimation(from: from, to: value, duration: duration, frames: frames)
        replaced?.end()
    }

    /// The value a transaction is moving a property to, if one is.
    func animatedTarget(_ property: SCNAnimatedProperty) -> SCNAnimatedValue? {
        implicitAnimations[property]?.to
    }

    /// Ends the properties' animations where they are, for a change that sets them outright.
    func cancelImplicitAnimations(_ properties: [SCNAnimatedProperty]) {
        for property in properties {
            implicitAnimations.removeValue(forKey: property)?.end()
        }
    }

    /// Moves the node's transaction animations on by `seconds`.
    func advanceImplicitAnimations(by seconds: TimeInterval) {
        guard !implicitAnimations.isEmpty else { return }
        for (property, animation) in implicitAnimations where animation.advance(by: seconds, node: sceneGraphNode) {
            // A completion may start another animation of the property: only this one is removed.
            if implicitAnimations[property] === animation {
                implicitAnimations[property] = nil
            }
            animation.end()
        }
    }
}

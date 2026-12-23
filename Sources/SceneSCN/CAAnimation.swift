// The package trait of this name decides, and a build without SwiftPM has no traits.
#if canImport(QuartzCore) && (QuartzCore || !SWIFT_PACKAGE)
@_exported import QuartzCore
#else
import Foundation
#if canImport(CoreGraphics)
@_exported import CoreGraphics
#endif

// Core Animation's animation classes, where there is no QuartzCore: as much as a SceneKit app gives a particle
// property controller. Nothing plays them on their own.

/// An animation, as Core Animation's `CAAnimation`.
open class CAAnimation: NSObject {

    /// Seconds one pass takes.
    open var duration: TimeInterval = 0

    open var repeatCount: Float = 0

    open var autoreverses = false

    open var isRemovedOnCompletion = true

    public override init() {
        super.init()
    }
}

/// An animation of one property, named by its key path.
open class CAPropertyAnimation: CAAnimation {

    open var keyPath: String?

    open var isAdditive = false

    open var isCumulative = false

    public override init() {
        super.init()
    }

    public convenience init(keyPath path: String?) {
        self.init()
        keyPath = path
    }
}

/// An animation from one value to another.
open class CABasicAnimation: CAPropertyAnimation {

    open var fromValue: Any?

    open var toValue: Any?

    open var byValue: Any?
}

/// How a keyframe animation moves between its values.
public struct CAAnimationCalculationMode: RawRepresentable, Hashable, Sendable {

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let linear = CAAnimationCalculationMode(rawValue: "linear")
    public static let discrete = CAAnimationCalculationMode(rawValue: "discrete")
    public static let paced = CAAnimationCalculationMode(rawValue: "paced")
    public static let cubic = CAAnimationCalculationMode(rawValue: "cubic")
    public static let cubicPaced = CAAnimationCalculationMode(rawValue: "cubicPaced")
}

/// An animation through a list of values, each at a fraction of the way through.
open class CAKeyframeAnimation: CAPropertyAnimation {

    open var values: [Any]?

    /// Ascending fractions, 0 to 1, one for each value; evenly spaced when nil.
    open var keyTimes: [NSNumber]?

    open var calculationMode: CAAnimationCalculationMode = .linear
}
#endif

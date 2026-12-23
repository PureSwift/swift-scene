#if canImport(GameController)
public import GameController
#endif
#if os(visionOS) && canImport(ARKit)
public import ARKit
#endif

// What anchors are held to on a headset. There's none here, so nothing's found: an anchor to any of these fails with
// `anchorNotSupported`, as one to a plane does.

extension AnchoringComponent.Target {

    /// Which hand, or which hand's controller.
    public enum Chirality: Hashable, Sendable, Codable {
        case either
        case left
        case right
    }

    /// A place on a hand.
    public struct HandLocation: Hashable, Sendable {

        public struct HandJoint: Hashable, Sendable {
            let name: String

            public static let wrist = HandJoint(name: "wrist")
            public static let forearmWrist = HandJoint(name: "forearmWrist")
            public static let forearmArm = HandJoint(name: "forearmArm")
            public static let thumbKnuckle = HandJoint(name: "thumbKnuckle")
            public static let thumbIntermediateBase = HandJoint(name: "thumbIntermediateBase")
            public static let thumbIntermediateTip = HandJoint(name: "thumbIntermediateTip")
            public static let thumbTip = HandJoint(name: "thumbTip")
            public static let indexFingerMetacarpal = HandJoint(name: "indexFingerMetacarpal")
            public static let indexFingerKnuckle = HandJoint(name: "indexFingerKnuckle")
            public static let indexFingerIntermediateBase = HandJoint(name: "indexFingerIntermediateBase")
            public static let indexFingerIntermediateTip = HandJoint(name: "indexFingerIntermediateTip")
            public static let indexFingerTip = HandJoint(name: "indexFingerTip")
            public static let littleFingerMetacarpal = HandJoint(name: "littleFingerMetacarpal")
            public static let littleFingerKnuckle = HandJoint(name: "littleFingerKnuckle")
            public static let littleFingerIntermediateBase = HandJoint(name: "littleFingerIntermediateBase")
            public static let littleFingerIntermediateTip = HandJoint(name: "littleFingerIntermediateTip")
            public static let littleFingerTip = HandJoint(name: "littleFingerTip")
            public static let middleFingerMetacarpal = HandJoint(name: "middleFingerMetacarpal")
            public static let middleFingerKnuckle = HandJoint(name: "middleFingerKnuckle")
            public static let middleFingerIntermediateBase = HandJoint(name: "middleFingerIntermediateBase")
            public static let middleFingerIntermediateTip = HandJoint(name: "middleFingerIntermediateTip")
            public static let middleFingerTip = HandJoint(name: "middleFingerTip")
            public static let ringFingerMetacarpal = HandJoint(name: "ringFingerMetacarpal")
            public static let ringFingerKnuckle = HandJoint(name: "ringFingerKnuckle")
            public static let ringFingerIntermediateBase = HandJoint(name: "ringFingerIntermediateBase")
            public static let ringFingerIntermediateTip = HandJoint(name: "ringFingerIntermediateTip")
            public static let ringFingerTip = HandJoint(name: "ringFingerTip")
        }

        enum Place: Hashable, Sendable {
            case palm
            case aboveHand
            case joint(HandJoint)
        }

        let place: Place

        public static let palm = HandLocation(place: .palm)
        public static let aboveHand = HandLocation(place: .aboveHand)
        public static let wrist = joint(for: .wrist)
        public static let thumbTip = joint(for: .thumbTip)
        public static let indexFingerTip = joint(for: .indexFingerTip)

        public static func joint(for joint: HandJoint) -> HandLocation { HandLocation(place: .joint(joint)) }
    }
}

extension AnchoringComponent {

    /// A controller or stylus held in a hand.
    public struct AccessoryAnchoringSource: Hashable, Sendable {

        public struct AccessoryType: Hashable, Sendable, Codable {
            public let identifier: String
            public let chirality: Target.Chirality

            public init(identifier: String, chirality: Target.Chirality) {
                self.identifier = identifier
                self.chirality = chirality
            }

            public static var leftController: AccessoryType { AccessoryType(identifier: "controller", chirality: .left) }
            public static var rightController: AccessoryType { AccessoryType(identifier: "controller", chirality: .right) }
            public static var eitherController: AccessoryType { AccessoryType(identifier: "controller", chirality: .either) }
            public static var stylus: AccessoryType { AccessoryType(identifier: "stylus", chirality: .either) }
        }

        let type: AccessoryType
        let location: String?

        public init(type: AccessoryType, location: String? = nil) {
            self.type = type
            self.location = location
        }

        /// The places on it that can be anchored to: none's known without tracking.
        public var accessoryLocations: [AccessoryLocation] { [] }

        public func locationName(named: String) -> AccessoryLocation? { accessoryLocations.first { $0.name == named } }

        #if canImport(GameController)
        /// Throws: controllers aren't tracked.
        public init(device: any GCDevice) async throws {
            throw RealityKitError.unsupported("This device can't track accessories.")
        }
        #endif

        #if os(visionOS) && canImport(ARKit)
        /// Throws: controllers aren't tracked.
        @available(visionOS 26.0, *)
        public init(accessory: Accessory) throws {
            throw RealityKitError.unsupported("This device can't track accessories.")
        }

        @available(visionOS 26.0, *)
        public var underlyingAccessory: Accessory? { nil }
        #endif
    }

    /// A place on an accessory.
    public struct AccessoryLocation: Hashable, Sendable {
        public var name: String?

        public static var origin: AccessoryLocation { AccessoryLocation(name: nil) }
    }
}

#if os(visionOS) && canImport(ARKit)
/// The anchor of ARKit's that an entity's held to. Nothing gives an entity one here.
public struct ARKitAnchorComponent: TransientComponent {
    public let anchor: any Anchor
}

public extension AnchorEntity {

    /// An anchor that's never found: nothing tracks it.
    convenience init(_ anchor: any Anchor) {
        self.init(.anchor(identifier: anchor.id))
    }
}
#endif

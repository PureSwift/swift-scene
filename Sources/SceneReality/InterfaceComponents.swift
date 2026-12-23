import Foundation
#if canImport(Accessibility)
import Accessibility
#endif
#if canImport(UIKit) && !os(watchOS)
public import UIKit
#endif

// Components for what's around the scene: input, accessibility and files.

// MARK: - Input

/// Which input reaches an entity, as RealityKit's `InputTargetComponent`. Kept: an app does its own hit tests.
public struct InputTargetComponent: Component, Hashable, Sendable {

    public struct InputType: OptionSet, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// Touching it.
        public static let direct = InputType(rawValue: 1 << 0)
        /// Looking at or pointing to it from afar.
        public static let indirect = InputType(rawValue: 1 << 1)
        public static let all: InputType = [.direct, .indirect]
    }

    public var isEnabled = true

    public var allowedInputTypes: InputType

    public init(allowedInputTypes: InputType = .all) {
        self.allowedInputTypes = allowedInputTypes
    }
}

// MARK: - Accessibility

#if !canImport(Darwin)
/// A string to be localised when it's shown, as Foundation's on Apple's platforms, which it lacks elsewhere: here it's
/// its key, as it is.
public struct LocalizedStringResource: Hashable, Sendable, Codable, ExpressibleByStringInterpolation,
                                       CustomStringConvertible {
    public let key: String

    public init(stringLiteral value: String) {
        key = value
    }

    public var description: String { key }
}

/// More about an element than its label and value, as Accessibility's on Apple's platforms.
public enum AXCustomContent {
    public enum Importance: UInt, Hashable, Sendable {
        case `default`
        case high
    }
}
#endif

/// What an entity tells assistive technologies, as RealityKit's `AccessibilityComponent`. Kept, for an app to pass on.
public struct AccessibilityComponent: Component {

    public struct SupportedActions: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let activate = SupportedActions(rawValue: 1 << 0)
        public static let increment = SupportedActions(rawValue: 1 << 1)
        public static let decrement = SupportedActions(rawValue: 1 << 2)
    }

    public struct CustomContent: Equatable {
        public var label: LocalizedStringResource
        public var value: LocalizedStringResource
        public var importance: AXCustomContent.Importance

        public init(label: LocalizedStringResource, value: LocalizedStringResource, importance: AXCustomContent.Importance) {
            self.label = label
            self.value = value
            self.importance = importance
        }
    }

    public var isAccessibilityElement = false
    public var label: LocalizedStringResource?
    public var value: LocalizedStringResource?
    public var systemActions: SupportedActions = []
    public var customActions: [LocalizedStringResource] = []
    public var customContent: [CustomContent] = []

    #if canImport(UIKit) && !os(watchOS)
    /// What a rotor steps through.
    public enum RotorType: Equatable {
        case system(UIAccessibilityCustomRotor.SystemRotorType)
        case custom(LocalizedStringResource)
    }

    public var traits: UIAccessibilityTraits = .none
    public var customRotors: [RotorType] = []
    #endif

    public init() {}
}

/// What assistive technologies ask of entities, as RealityKit's `AccessibilityEvents`. An app that passes
/// `AccessibilityComponent`s on sends them, with `Scene.post`.
public enum AccessibilityEvents {

    public struct Activate: Event, EntityEvent {
        public var entity: Entity
        public init(entity: Entity) { self.entity = entity }
        public var eventEntity: Entity? { entity }
    }

    public struct Increment: Event, EntityEvent {
        public var entity: Entity
        public init(entity: Entity) { self.entity = entity }
        public var eventEntity: Entity? { entity }
    }

    public struct Decrement: Event, EntityEvent {
        public var entity: Entity
        public init(entity: Entity) { self.entity = entity }
        public var eventEntity: Entity? { entity }
    }

    #if canImport(UIKit) && !os(watchOS)
    /// A rotor's asked for its next item, or the one before: give `resultHandler` it.
    public struct RotorNavigation: Event, EntityEvent, @unchecked Sendable {
        public let rotorType: AccessibilityComponent.RotorType
        public let hostEntity: Entity
        public let currentItem: Any?
        public let searchDirection: UIAccessibilityCustomRotor.Direction
        public let resultHandler: (Any) -> Void

        public init(rotorType: AccessibilityComponent.RotorType, hostEntity: Entity, currentItem: Any?,
                    searchDirection: UIAccessibilityCustomRotor.Direction, resultHandler: @escaping (Any) -> Void) {
            self.rotorType = rotorType
            self.hostEntity = hostEntity
            self.currentItem = currentItem
            self.searchDirection = searchDirection
            self.resultHandler = resultHandler
        }

        public var eventEntity: Entity? { hostEntity }
    }
    #endif

    public struct CustomAction: Event, EntityEvent {
        public var entity: Entity
        /// Which of its `customActions`.
        public var key: LocalizedStringResource

        public init(key: LocalizedStringResource, entity: Entity) {
            self.key = key
            self.entity = entity
        }

        public var eventEntity: Entity? { entity }
    }
}

extension Entity {

    private var accessibility: AccessibilityComponent {
        get { components[AccessibilityComponent.self] ?? AccessibilityComponent() }
        set { components[AccessibilityComponent.self] = newValue }
    }

    #if canImport(UIKit) && !os(watchOS)
    public var accessibilityTraits: UIAccessibilityTraits {
        get { accessibility.traits }
        set { accessibility.traits = newValue }
    }

    public var accessibilityCustomRotors: [AccessibilityComponent.RotorType] {
        get { accessibility.customRotors }
        set { accessibility.customRotors = newValue }
    }
    #endif

    public var isAccessibilityElement: Bool {
        get { accessibility.isAccessibilityElement }
        set { accessibility.isAccessibilityElement = newValue }
    }

    public var accessibilityLabelKey: LocalizedStringResource? {
        get { accessibility.label }
        set { accessibility.label = newValue }
    }

    public var accessibilityValue: LocalizedStringResource? {
        get { accessibility.value }
        set { accessibility.value = newValue }
    }

    public var accessibilitySystemActions: AccessibilityComponent.SupportedActions {
        get { accessibility.systemActions }
        set { accessibility.systemActions = newValue }
    }

    public var accessibilityCustomActions: [LocalizedStringResource] {
        get { accessibility.customActions }
        set { accessibility.customActions = newValue }
    }

    public var accessibilityCustomContent: [AccessibilityComponent.CustomContent] {
        get { accessibility.customContent }
        set { accessibility.customContent = newValue }
    }
}

// MARK: - Files

/// Entities in another file, read below its entity when they're asked for, as RealityKit's `ReferenceComponent`.
/// `loadReference` reads them, whatever the policy: nothing is read by itself.
public struct ReferenceComponent: Component {

    public enum LoadingPolicy: Hashable, Sendable {
        case onDemand
        case immediate
    }

    public enum ReferenceState: Hashable, Sendable {
        case notLoaded
        case loading
        case loaded
    }

    private let name: String
    private let bundle: Bundle

    public let loadingPolicy: LoadingPolicy

    public private(set) var state = ReferenceState.notLoaded

    /// What was read: a child of the component's entity.
    public private(set) var reference: Entity?

    public init(named name: String, loadingPolicy: LoadingPolicy = .onDemand) {
        self.init(named: name, in: .main, loadingPolicy: loadingPolicy)
    }

    public init(named name: String, in bundle: Bundle, loadingPolicy: LoadingPolicy = .onDemand) {
        self.name = name
        self.bundle = bundle
        self.loadingPolicy = loadingPolicy
    }

    /// From a bundle by its path; the main one for none, or a path there's no bundle at.
    public init(named name: String, at bundlePath: String = "", loadingPolicy: LoadingPolicy = .onDemand) {
        let bundle = bundlePath.isEmpty ? nil : Bundle(path: bundlePath)
        self.init(named: name, in: bundle ?? .main, loadingPolicy: loadingPolicy)
    }

    /// Reads what an entity's component names, and puts it below the entity, before it returns.
    @MainActor
    public static func loadReference(at entity: Entity) throws {
        guard var component = entity.components[ReferenceComponent.self] else {
            throw RealityKitError.resourceNotFound("\(entity.name) has no ReferenceComponent")
        }
        guard component.state == .notLoaded else { return }
        let reference = try Entity.load(named: component.name, in: component.bundle)
        entity.addChild(reference)
        component.reference = reference
        component.state = .loaded
        entity.components.set(component)
    }

    /// Reads what an entity's component names, and puts it below the entity.
    @MainActor
    public static func loadReference(at entity: Entity) async throws {
        guard var component = entity.components[ReferenceComponent.self] else {
            throw RealityKitError.resourceNotFound("\(entity.name) has no ReferenceComponent")
        }
        guard component.state == .notLoaded else { return }
        component.state = .loading
        entity.components.set(component)
        do {
            let reference = try await Entity(named: component.name, in: component.bundle)
            entity.addChild(reference)
            component.reference = reference
            component.state = .loaded
            entity.components.set(component)
        } catch {
            component.state = .notLoaded
            entity.components.set(component)
            throw error
        }
    }

    /// Takes away what was read.
    @MainActor
    public static func releaseReference(at entity: Entity) throws {
        guard var component = entity.components[ReferenceComponent.self] else {
            throw RealityKitError.resourceNotFound("\(entity.name) has no ReferenceComponent")
        }
        component.reference?.removeFromParent()
        component.reference = nil
        component.state = .notLoaded
        entity.components.set(component)
    }
}

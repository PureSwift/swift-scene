#if canImport(SwiftUI) && !os(watchOS) && !os(tvOS)
import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality
import SceneRealityPhysics
import SwiftUI
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
typealias PlatformView = NSView
#else
import UIKit
typealias PlatformView = UIView
#endif

/// The views attached to a `RealityView`'s entities, laid out in it but not seen: what's seen is a picture of each, among
/// the entities. Where one's picture is pressed, the view's moved for the same place of it to be under the pointer, so it
/// takes the press, and what follows, as it would anywhere.
@MainActor
final class PanelShade: PlatformView {

    private weak var view: ARView?
    private var hosts: [ObjectIdentifier: PanelHost] = [:]

    /// The views with entities, by their scenes.
    private static var shown: [ObjectIdentifier: Weak] = [:]

    private struct Weak { weak var shade: PanelShade? }

    static func shade(of scene: SceneReality.Scene?) -> PanelShade? {
        scene.flatMap { shown[ObjectIdentifier($0)]?.shade }
    }

    init(in view: ARView) {
        self.view = view
        super.init(frame: view.bounds)
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        alphaValue = 0
        autoresizingMask = [.width, .height]
        #else
        alpha = 0
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #endif
        view.addSubview(self)
        Self.shown = Self.shown.filter { $0.value.shade != nil }
        Self.shown[ObjectIdentifier(view.scene)] = Weak(shade: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It isn't made from a file") }

    /// The view of a panel, which is in this from now on.
    func host(for panel: ViewPanel, showing content: AnyView) -> PanelHost {
        if let known = hosts[ObjectIdentifier(panel)] { return known }
        let host = PanelHost(panel, content)
        addSubview(host)
        hosts[ObjectIdentifier(panel)] = host
        return host
    }

    // MARK: Where one's pressed

    private struct Hit {
        let panel: ViewPanel
        let entity: Entity
        /// From its top left, in its points.
        let place: CGPoint
        /// The points of the view to one of it there.
        let scale: CGFloat
    }

    /// Where a ray meets the front of a panel's plane, in its space.
    private static func place(on world: Matrix4x4, _ ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> SIMD3<Float>? {
        guard let inverse = world.inverted else { return nil }
        let origin = inverse.transformPoint(ray.origin), direction = inverse.transformDirection(ray.direction)
        guard direction.z < 0, origin.z > 0 else { return nil }
        return origin - direction * (origin.z / direction.z)
    }

    /// A place of a panel so big, in its points from its top left.
    private static func points(_ place: SIMD3<Float>, _ size: SIMD2<Float>) -> CGPoint {
        CGPoint(x: CGFloat(place.x + size.x / 2) * pointsPerMetre, y: CGFloat(size.y / 2 - place.y) * pointsPerMetre)
    }

    /// The nearest panel facing the pointer that's under it, and not behind something that can be hit.
    private func hit(at point: CGPoint) -> Hit? {
        guard let view, let ray = view.ray(through: point) else { return nil }
        var nearest: (distance: Float, hit: Hit)?
        var found: Set<ObjectIdentifier> = []
        for entity in view.scene.performQuery(EntityQuery(where: .has(ViewAttachmentComponent.self))) where entity.isActive {
            guard let panel = entity.components[ViewAttachmentComponent.self]?.panel else { continue }
            found.insert(ObjectIdentifier(panel))
            // Where no frame's been drawn with it yet, it isn't in this yet.
            _ = panel.model(in: view.scene)
            let world = entity.transformMatrix(relativeTo: nil), size = panel.size
            guard size.x > 0, size.y > 0, let place = Self.place(on: world, ray), abs(place.x) <= size.x / 2, abs(place.y) <= size.y / 2 else { continue }
            let there = world.transformPoint(place), distance = (there - ray.origin).length
            guard distance < nearest?.distance ?? .infinity else { continue }
            let step = size.x / 8, beside = world.transformPoint(place + SIMD3(place.x > 0 ? -step : step, 0, 0))
            guard let from = view.project(there), let to = view.project(beside) else { continue }
            let points = CGFloat(step) * pointsPerMetre
            nearest = (distance, Hit(panel: panel, entity: entity, place: Self.points(place, size),
                                     scale: hypot(to.x - from.x, to.y - from.y) / points))
        }
        for (key, host) in hosts where !found.contains(key) {
            host.removeFromSuperview()
            hosts[key] = nil
        }
        guard let nearest else { return nil }
        let blocker = view.scene.raycast(origin: ray.origin, direction: ray.direction, length: nearest.distance, query: .nearest)
        return blocker.isEmpty ? nearest.hit : nil
    }

    /// What's pressed at a point of the view; nil where it isn't a panel. It's been moved to be there.
    func pressed(at point: CGPoint) -> PlatformView? {
        guard let hit = hit(at: point), let host = hosts[ObjectIdentifier(hit.panel)], hit.scale > 0 else { return nil }
        host.place(hit.place, at: point, scale: hit.scale)
        host.lastPressed = Date()
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        if NSApp.currentEvent?.type != .mouseMoved { follow(hit.entity, host) }
        #endif
        return host.pressed(at: point)
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    private var following: Any?
    private var tracking: CFRunLoopObserver?

    /// Keeps the place of a panel that's under the pointer there while it's dragged, however the panel's turned.
    private func follow(_ entity: Entity, _ host: PanelHost) {
        stopFollowing()
        following = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self, weak entity, weak host] event in
            MainActor.assumeIsolated {
                guard let self, let entity, let host, event.window === self.view?.window else { return }
                self.keep(host, of: entity, under: event.locationInWindow)
                if event.type == .leftMouseUp { self.stopFollowing() }
            }
            return event
        }
        // Before macOS 27 AppKit's own controls take the mouse's events from the app themselves until it's
        // let go, which monitors don't hear of. They wait for each in this mode, so this goes before they're given it. Where
        // more came while they were busy they take the last without waiting, so it's read a little off until the next.
        let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        tracking = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { [weak self, weak entity, weak host] _, _ in
            MainActor.assumeIsolated {
                guard let self, let entity, let host, let window = self.view?.window else { return }
                self.keep(host, of: entity, under: window.mouseLocationOutsideOfEventStream)
                if NSEvent.pressedMouseButtons & 1 == 0 { self.stopFollowing() }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), tracking, CFRunLoopMode(RunLoop.Mode.eventTracking.rawValue as CFString))
    }

    /// Moves a panel's view for what's under a point of the window to be what's there on the panel.
    private func keep(_ host: PanelHost, of entity: Entity, under location: CGPoint) {
        guard let view else { return }
        let point = view.convert(location, from: nil)
        guard let ray = view.ray(through: point), let place = Self.place(on: entity.transformMatrix(relativeTo: nil), ray) else { return }
        host.place(Self.points(place, SIMD2(Float(host.size.width), Float(host.size.height)) / Float(pointsPerMetre)), at: point, scale: 1)
        host.lastPressed = Date()
    }

    private func stopFollowing() {
        if let following { NSEvent.removeMonitor(following) }
        if let tracking { CFRunLoopObserverInvalidate(tracking) }
        (following, tracking) = (nil, nil)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #else
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    #endif
}

/// One view that's attached.
@MainActor
final class PanelHost: PlatformView {

    var lastPressed = Date.distantPast
    private var lastSeen = Date.distantPast
    private var pixels: Data?
    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    private let content: NSHostingView<AnyView>
    #else
    private let controller: UIHostingController<AnyView>
    private var content: UIView { controller.view }
    #endif

    private(set) var size = CGSize.zero

    init(_ panel: ViewPanel, _ view: AnyView) {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        content = NSHostingView(rootView: view)
        #else
        controller = UIHostingController(rootView: view)
        controller.view.backgroundColor = .clear
        #endif
        super.init(frame: .zero)
        addSubview(content)
        layOut()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It isn't made from a file") }

    func show(_ view: AnyView) {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        content.rootView = view
        #else
        controller.rootView = view
        #endif
        lastSeen = .distantPast
    }

    /// As big as it asks to be.
    private func layOut() {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        let wanted = content.fittingSize
        #else
        let wanted = controller.sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        #endif
        guard wanted != size else { return }
        size = wanted
        content.frame = CGRect(origin: .zero, size: size)
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        setFrameSize(size)
        content.layoutSubtreeIfNeeded()
        #else
        bounds = CGRect(origin: .zero, size: size)
        content.layoutIfNeeded()
        #endif
    }

    /// Puts a place of it, from its top left, at a point of what it's in.
    func place(_ place: CGPoint, at point: CGPoint, scale: CGFloat) {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        // Its own size: SwiftUI takes no account of how a view it's in is scaled.
        setFrameOrigin(CGPoint(x: point.x - place.x, y: point.y - (size.height - place.y)))
        #else
        transform = CGAffineTransform(scaleX: scale, y: scale)
        center = CGPoint(x: point.x + (size.width / 2 - place.x) * scale, y: point.y + (size.height / 2 - place.y) * scale)
        #endif
    }

    func pressed(at point: CGPoint) -> PlatformView? {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        hitTest(point)
        #else
        hitTest(convert(point, from: superview), with: nil)
        #endif
    }

    /// A picture of it, two pixels a point; nil when it looks as it did. It's looked at often enough to move as it's used.
    func picture() -> (image: CGImage, size: CGSize)? {
        let now = Date()
        guard now.timeIntervalSince(lastSeen) > (now.timeIntervalSince(lastPressed) < 1 ? 0 : 1.0 / 15) else { return nil }
        lastSeen = now
        layOut()
        let width = Int((size.width * 2).rounded(.up)), height = Int((size.height * 2).rounded(.up))
        guard width > 0, height > 0 else { return nil }
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .retagging(with: .sRGB) else { return nil }
        bitmap.size = size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let image = bitmap.cgImage
        #else
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (2, false, .standard)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            if !content.drawHierarchy(in: content.bounds, afterScreenUpdates: false) { content.layer.render(in: context.cgContext) }
        }.cgImage
        #endif
        guard let image, let seen = image.dataProvider?.data as Data?, seen != pixels else { return nil }
        pixels = seen
        return (image, size)
    }
}
#endif

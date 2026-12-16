#if (canImport(AppKit) && !targetEnvironment(macCatalyst)) || (canImport(UIKit) && !os(watchOS))
import Foundation
import QuartzCore

/// How fast a view's frames come and how long each takes to make, over half a second at a time.
struct FrameStatistics {

    private static let period: TimeInterval = 0.5

    private var start: TimeInterval?
    private var frames = 0
    private var cost: TimeInterval = 0

    private(set) var framesPerSecond: Double = 0
    /// Seconds to move the scene on and draw it.
    private(set) var frameTime: TimeInterval = 0

    /// Counts a frame shown at a time. True when there's something new to write.
    mutating func add(at time: TimeInterval, cost: TimeInterval) -> Bool {
        guard let start, time >= start else {
            self.start = time
            frames = 0
            self.cost = 0
            return false
        }
        frames += 1
        self.cost += cost
        guard time - start >= Self.period else { return false }
        framesPerSecond = Double(frames) / (time - start)
        frameTime = self.cost / Double(frames)
        self.start = time
        frames = 0
        self.cost = 0
        return true
    }

    func text(entities: Int) -> String {
        String(format: "%.0f fps\n%.1f ms\n%d %@", framesPerSecond, frameTime * 1000, entities, entities == 1 ? "entity" : "entities")
    }
}

/// Writes a view's statistics over its bottom left corner, while `showStatistics` is among its `debugOptions`.
@MainActor
final class StatisticsOverlay {

    private static let size = CGSize(width: 96, height: 44)

    private var statistics = FrameStatistics()
    private(set) var layer: CATextLayer?

    /// Counts a frame, and shows or takes away what's written as the view asks.
    func update(_ view: ARView, at time: TimeInterval, cost: TimeInterval) {
        guard view.debugOptions.contains(.showStatistics), let frame = view.frameLayer else {
            layer?.removeFromSuperlayer()
            layer = nil
            statistics = FrameStatistics()
            return
        }
        let layer = layer ?? Self.makeLayer()
        if layer.superlayer !== frame { frame.addSublayer(layer) }
        self.layer = layer
        layer.contentsScale = view.contentScaleFactor
        layer.frame = CGRect(origin: CGPoint(x: 8, y: ARView.pointsGoUp ? 8 : view.bounds.height - Self.size.height - 8), size: Self.size)
        if statistics.add(at: time, cost: cost) {
            layer.string = statistics.text(entities: view.scene.performQuery(EntityQuery()).reduce(0) { count, _ in count + 1 })
        }
    }

    private static func makeLayer() -> CATextLayer {
        let layer = CATextLayer()
        layer.fontSize = 11
        layer.foregroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        layer.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.5)
        layer.zPosition = 1
        return layer
    }
}
#endif

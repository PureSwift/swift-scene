// How a 3D Viewer's controller strip, border, badge and grow boxes look. The pictures are this library's own.

import SceneCore

/// Paints shapes into an image of a part of a window, each pixel sampled 16 times for smooth edges.
struct Q3ViewerPainter {

    /// The part of the window painted.
    let area: Q3ViewerRect
    private(set) var image: ImageBuffer

    init(_ area: Q3ViewerRect, background: Shade) {
        self.area = area
        var pixels: [UInt8] = []
        pixels.reserveCapacity(area.width * area.height * 4)
        for _ in 0..<(area.width * area.height) { pixels += [background.level, background.level, background.level, 255] }
        image = ImageBuffer(width: area.width, height: area.height, format: .rgba8, pixels: pixels)
    }

    /// A grey.
    struct Shade {
        var level: UInt8
        static let black = Shade(level: 0)
        static let darkest = Shade(level: 0x44)
        static let dark = Shade(level: 0x88)
        static let pressed = Shade(level: 0xAA)
        static let face = Shade(level: 0xDD)
        static let light = Shade(level: 0xFF)
    }

    /// Fills a rectangle of the window.
    mutating func fill(_ rect: Q3ViewerRect, _ shade: Shade) {
        let columns = max(rect.left, area.left)..<max(max(rect.left, area.left), min(rect.right, area.right))
        for y in max(rect.top, area.top)..<max(max(rect.top, area.top), min(rect.bottom, area.bottom)) {
            for x in columns { blend(shade, 16, x: x, y: y) }
        }
    }

    /// Fills what a shape covers within a rectangle of the window. The shape's points are from the rectangle's middle.
    mutating func fill(_ rect: Q3ViewerRect, _ shade: Shade, where covers: (Q3Point2D) -> Bool) {
        let middle = Q3Point2D(Float(rect.left + rect.right), Float(rect.top + rect.bottom)) / 2
        for y in rect.top..<max(rect.top, rect.bottom) {
            for x in rect.left..<max(rect.left, rect.right) where area.contains(x: x, y: y) {
                var covered = 0
                for sample in 0..<16 {
                    let offset = Q3Point2D(Float(sample & 3), Float(sample >> 2)) / 4 + 0.125
                    if covers(Q3Point2D(Float(x), Float(y)) + offset - middle) { covered += 1 }
                }
                if covered > 0 { blend(shade, covered, x: x, y: y) }
            }
        }
    }

    private mutating func blend(_ shade: Shade, _ covered: Int, x: Int, y: Int) {
        let at = (y - area.top) * image.bytesPerRow + (x - area.left) * 4
        for channel in at..<(at + 3) {
            let mixed = Int(image.pixels[channel]) * (16 - covered) + Int(shade.level) * covered
            image.pixels[channel] = UInt8((mixed + 8) / 16)
        }
    }

    /// A raised edge around a rectangle, or a sunken one.
    mutating func bevel(_ rect: Q3ViewerRect, isSunken: Bool) {
        let first = isSunken ? Shade.dark : .light, second = isSunken ? Shade.light : .dark
        fill(Q3ViewerRect(left: rect.left, top: rect.top, right: rect.right, bottom: rect.top + 1), first)
        fill(Q3ViewerRect(left: rect.left, top: rect.top, right: rect.left + 1, bottom: rect.bottom), first)
        fill(Q3ViewerRect(left: rect.left, top: rect.bottom - 1, right: rect.right, bottom: rect.bottom), second)
        fill(Q3ViewerRect(left: rect.right - 1, top: rect.top, right: rect.right, bottom: rect.bottom), second)
    }

    mutating func growBox(_ rect: Q3ViewerRect) {
        fill(rect, .face)
        bevel(rect, isSunken: false)
        // Two overlapping windows, the smaller growing to the larger.
        fill(rect, .darkest) { p in Shape.frame(p, Q3Point2D(1.5, 1.5), half: Q3Point2D(4, 4)) }
        fill(rect, .darkest) { p in Shape.frame(p, Q3Point2D(-2, -2), half: Q3Point2D(2.5, 2.5)) }
    }

    /// A button with its picture.
    mutating func button(_ button: Q3ViewerFlags, in rect: Q3ViewerRect, isPressed: Bool, isActive: Bool) {
        fill(rect, isPressed ? .pressed : .face)
        bevel(rect, isSunken: isPressed)
        let ink = isActive ? Shade.black : .dark
        var icon = rect
        if button == .buttonCamera || button == .buttonOptions {
            // The arrow of a button with a menu.
            icon.right -= 10
            let arrow = Q3ViewerRect(left: icon.right - 3, top: rect.top, right: rect.right - 1, bottom: rect.bottom)
            fill(arrow, ink) { p in Shape.triangle(p, tip: Q3Point2D(0, 2), base: Q3Point2D(0, -2), halfWidth: 3.5) }
        }
        fill(icon, ink) { p in Shape.covers(button, p) }
    }

    /// The badge: a box in perspective on a button.
    mutating func badge(_ rect: Q3ViewerRect) {
        fill(rect, .face)
        bevel(rect, isSunken: false)
        fill(rect, .black) { p in Shape.cube(p) }
    }
}

/// The shapes of the buttons' pictures, about the middle, y down.
private enum Shape {

    static func covers(_ button: Q3ViewerFlags, _ p: Q3Point2D) -> Bool {
        switch button {
        case .buttonCamera:
            // A box with a viewfinder and a lens.
            let lens = Q3Math.length(Q3Vector3D(p.x, p.y - 1, 0))
            return (box(p, Q3Point2D(0, 1), half: Q3Point2D(8, 5)) || box(p, Q3Point2D(0, -5), half: Q3Point2D(3, 1.5)))
                && !(lens < 3.6 && lens > 2.2)
        case .buttonTruck:
            // An arrow away, small, and one closer, large.
            return line(p, Q3Point2D(0, -5), Q3Point2D(0, 4), 2) || triangle(p, tip: Q3Point2D(0, -9), base: Q3Point2D(0, -5), halfWidth: 3)
                || triangle(p, tip: Q3Point2D(0, 9), base: Q3Point2D(0, 2.5), halfWidth: 6)
        case .buttonOrbit:
            // An arrow around a circle.
            let distance = (p.x * p.x + p.y * p.y).squareRoot()
            let ring = abs(distance - 6) < 1.1 && !(p.x > 0 && p.y < 0)
            return ring || triangle(p, tip: Q3Point2D(5, -6), base: Q3Point2D(0, -6), halfWidth: 3.5)
        case .buttonZoom:
            let q = p - Q3Point2D(-2, -2), distance = (q.x * q.x + q.y * q.y).squareRoot()
            return abs(distance - 5) < 0.9 || line(p, Q3Point2D(1.8, 1.8), Q3Point2D(7, 7), 2.6)
        case .buttonDolly:
            // Arrows four ways.
            let q = Q3Point2D(abs(p.x), abs(p.y))
            return line(q, .zero, Q3Point2D(6, 0), 1.6) || line(q, .zero, Q3Point2D(0, 6), 1.6)
                || triangle(q, tip: Q3Point2D(9, 0), base: Q3Point2D(5, 0), halfWidth: 3)
                || triangle(q, tip: Q3Point2D(0, 9), base: Q3Point2D(0, 5), halfWidth: 3)
        case .buttonReset:
            // A house.
            return triangle(p, tip: Q3Point2D(0, -8), base: Q3Point2D(0, 0), halfWidth: 9)
                || box(p, Q3Point2D(0, 3.5), half: Q3Point2D(6, 3.5)) && !box(p, Q3Point2D(0, 4.5), half: Q3Point2D(1.5, 2.6))
        default:
            // A list.
            for y in [Float(-5), 0, 5] {
                if box(p, Q3Point2D(-6.5, y), half: Q3Point2D(1.2, 1.2)) || box(p, Q3Point2D(2, y), half: Q3Point2D(5.5, 0.8)) { return true }
            }
            return false
        }
    }

    static func cube(_ p: Q3Point2D) -> Bool {
        let left = Float(-8), right = Float(3), top = Float(-3), bottom = Float(8), depth = Float(5), width = Float(1.2)
        for (a, b) in [(Q3Point2D(left, top), Q3Point2D(right, top)), (Q3Point2D(right, top), Q3Point2D(right, bottom)),
                       (Q3Point2D(right, bottom), Q3Point2D(left, bottom)), (Q3Point2D(left, bottom), Q3Point2D(left, top)),
                       (Q3Point2D(left, top), Q3Point2D(left + depth, top - depth)),
                       (Q3Point2D(left + depth, top - depth), Q3Point2D(right + depth, top - depth)),
                       (Q3Point2D(right, top), Q3Point2D(right + depth, top - depth)),
                       (Q3Point2D(right + depth, top - depth), Q3Point2D(right + depth, bottom - depth)),
                       (Q3Point2D(right + depth, bottom - depth), Q3Point2D(right, bottom))] where line(p, a, b, width) { return true }
        return false
    }

    static func box(_ p: Q3Point2D, _ center: Q3Point2D, half: Q3Point2D) -> Bool {
        abs(p.x - center.x) <= half.x && abs(p.y - center.y) <= half.y
    }

    /// A box's outline, a pixel wide.
    static func frame(_ p: Q3Point2D, _ center: Q3Point2D, half: Q3Point2D) -> Bool {
        box(p, center, half: half) && !box(p, center, half: half - 1)
    }

    static func line(_ p: Q3Point2D, _ a: Q3Point2D, _ b: Q3Point2D, _ width: Float) -> Bool {
        let along = b - a, from = p - a
        let t = max(0, min(1, (from.x * along.x + from.y * along.y) / max(along.x * along.x + along.y * along.y, 1e-6)))
        let off = from - along * t
        return off.x * off.x + off.y * off.y <= width * width / 4
    }

    /// A triangle from its tip to the middle of its base.
    static func triangle(_ p: Q3Point2D, tip: Q3Point2D, base: Q3Point2D, halfWidth: Float) -> Bool {
        let axis = base - tip, from = p - tip, square = axis.x * axis.x + axis.y * axis.y
        let t = (from.x * axis.x + from.y * axis.y) / square
        let off = from - axis * t
        return t >= 0 && t <= 1 && (off.x * off.x + off.y * off.y).squareRoot() <= halfWidth * t
    }
}

extension Q3Viewer {

    /// Draws everything but the picture.
    func drawControls() throws(Q3Error) {
        guard let drawContext = view.drawContext else { throw .drawContextNotSet }
        try drawBorder(drawContext)
        if let strip = stripRect, strip.width > 0, strip.height > 0 {
            var painter = Q3ViewerPainter(strip, background: .face)
            painter.fill(Q3ViewerRect(left: strip.left, top: strip.top, right: strip.right, bottom: strip.top + 1), .black)
            let isActive = flags.contains(.active)
            for button in Self.buttons {
                guard let rect = rect(of: button) else { continue }
                painter.button(button, in: rect, isPressed: isPressed(button), isActive: isActive)
            }
            if let box = paneGrowRect ?? windowGrowRect { painter.growBox(box) }
            try drawContext.draw(painter.image, x: strip.left, y: strip.top)
        }
        try drawOverlays()
    }

    private func isPressed(_ button: Q3ViewerFlags) -> Bool {
        if case .reset(let isInside) = tracking, button == .buttonReset { return isInside }
        return button == currentButton || button == pressedMenu
    }

    /// Draws what lies over the picture: the badge, and without a strip, the window's grow box.
    func drawOverlays() throws(Q3Error) {
        guard let drawContext = view.drawContext else { throw .drawContextNotSet }
        if let badge = badgeRect {
            var painter = Q3ViewerPainter(badge, background: .face)
            painter.badge(badge)
            try drawContext.draw(painter.image, x: badge.left, y: badge.top)
        }
        if let box = windowGrowRect, stripRect == nil {
            var painter = Q3ViewerPainter(box, background: .face)
            painter.growBox(box)
            try drawContext.draw(painter.image, x: box.left, y: box.top)
        }
    }

    /// The frame, and the drag border within it, as the picture's four sides.
    private func drawBorder(_ drawContext: Q3DrawContext) throws(Q3Error) {
        let area = pictureArea, width = borderWidth
        guard width > 0, area.width > 2 * width, area.height > 2 * width else { return }
        let hasFrame = flags.contains(.drawFrame), content = area.inset(by: width)
        for side in [Q3ViewerRect(left: area.left, top: area.top, right: area.right, bottom: content.top),
                     Q3ViewerRect(left: area.left, top: content.bottom, right: area.right, bottom: area.bottom),
                     Q3ViewerRect(left: area.left, top: content.top, right: content.left, bottom: content.bottom),
                     Q3ViewerRect(left: content.right, top: content.top, right: area.right, bottom: content.bottom)] {
            var painter = Q3ViewerPainter(side, background: .face)
            if flags.contains(.drawDragBorder) {
                painter.bevel(area.inset(by: hasFrame ? 1 : 0), isSunken: false)
                painter.bevel(content.inset(by: -1), isSunken: true)
            }
            if hasFrame {
                for edge in [Q3ViewerRect(left: area.left, top: area.top, right: area.right, bottom: area.top + 1),
                             Q3ViewerRect(left: area.left, top: area.bottom - 1, right: area.right, bottom: area.bottom),
                             Q3ViewerRect(left: area.left, top: area.top, right: area.left + 1, bottom: area.bottom),
                             Q3ViewerRect(left: area.right - 1, top: area.top, right: area.right, bottom: area.bottom)] {
                    painter.fill(edge, .black)
                }
            }
            try drawContext.draw(painter.image, x: side.left, y: side.top)
        }
    }
}

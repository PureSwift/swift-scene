import Foundation
import SceneReality
import FreeTypeSwift

/// A font's glyphs as outlines, read once with FreeType in the font's own units.
enum TextGlyphs {

    /// The FreeType library every face is opened with; nil when FreeType can't start.
    static let library: FreeTypeLibrary? = try? FreeTypeLibrary()

    /// Held while FreeType's library or FontConfig's configuration is used: both are shared, and neither may be used
    /// from two threads at once.
    private static let lock = NSLock()

    /// Runs `body` holding the lock, which isn't recursive.
    static func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    /// One glyph: how far it moves the pen, and its outline's closed contours, in font units, y up.
    struct Glyph {
        var index: UInt32
        var advance: Float
        var contours: [[SIMD2<Float>]]
    }

    /// What layout needs of a font, for the characters of a string.
    struct Font {
        var unitsPerEM: Float
        var ascender: Float
        /// Below the baseline, positive.
        var descender: Float
        var lineHeight: Float
        var glyphs: [Unicode.Scalar: Glyph]
        /// Extra space between pairs of glyphs, by their indices, in font units.
        var kerning: [SIMD2<UInt32>: Float]
    }

    /// The font's glyphs for a string's characters, an ellipsis and a space, curves cut into lines that stray from them
    /// by at most `flatness` of the font's em.
    static func load(_ file: FontFile, for string: String, flatness: Float) -> Font? {
        locked { read(file, for: string, flatness: flatness) }
    }

    /// `load`, with the lock held: the face is opened and closed inside it.
    private static func read(_ file: FontFile, for string: String, flatness: Float) -> Font? {
        guard let library, let face = try? library.face(path: file.path, index: file.index) else { return nil }
        let tolerance = Float(max(face.unitsPerEM, 1)) * flatness
        let scalars = Set(string.unicodeScalars).union(["…", " "])
        var glyphs: [Unicode.Scalar: Glyph] = [:]
        for scalar in scalars where scalar != "\n" {
            let index = face.glyphIndex(for: scalar)
            if index == 0, scalar == "…" { continue }
            guard let glyph = try? face.glyph(at: index, flags: [.noScale, .noBitmap]) else { continue }
            glyphs[scalar] = Glyph(index: index, advance: Float(glyph.advanceX),
                                   contours: glyph.outline.map { flatten($0.elements.map(Segment.init), tolerance: tolerance) } ?? [])
        }
        var kerning: [SIMD2<UInt32>: Float] = [:]
        if face.hasKerning {
            let indices = Set(glyphs.values.map(\.index))
            for left in indices {
                for right in indices {
                    if let delta = try? face.kerning(leftGlyph: left, rightGlyph: right, mode: .unscaled), delta != 0 {
                        kerning[SIMD2(left, right)] = Float(delta)
                    }
                }
            }
        }
        let ascender = Float(face.designAscender), descender = Float(-face.designDescender)
        return Font(unitsPerEM: Float(max(face.unitsPerEM, 1)), ascender: ascender, descender: descender,
                    lineHeight: max(Float(face.designLineHeight), ascender + descender), glyphs: glyphs,
                    kerning: kerning)
    }

    /// One step of an outline, in font units.
    enum Segment {
        case move(SIMD2<Float>)
        case line(SIMD2<Float>)
        case quad(SIMD2<Float>, SIMD2<Float>)
        case cubic(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)
        case close

        init(_ element: OutlineElement) {
            func point(_ p: OutlinePoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
            switch element {
            case .moveTo(let p): self = .move(point(p))
            case .lineTo(let p): self = .line(point(p))
            case .quadCurveTo(let c, let to): self = .quad(point(c), point(to))
            case .curveTo(let c1, let c2, let to): self = .cubic(point(c1), point(c2), point(to))
            case .close: self = .close
            }
        }
    }

    /// How many lines keep a curve within `tolerance` of itself: a curve cut into n even steps strays from its chords
    /// by at most an eighth of its greatest second derivative over n², at least 1 line and at most 32.
    static func lineCount(secondDerivative: Float, tolerance: Float) -> Int {
        guard tolerance > 0 else { return 32 }
        let n = (secondDerivative / (8 * tolerance)).squareRoot().rounded(.up)
        return n.isFinite ? min(max(Int(n), 1), 32) : 1
    }

    /// An outline's contours as closed polygons, without their closing point; each curve cut into as many lines as
    /// keep it within `tolerance` of the curve.
    static func flatten(_ elements: [Segment], tolerance: Float) -> [[SIMD2<Float>]] {
        func length(_ v: SIMD2<Float>) -> Float { (v * v).sum().squareRoot() }
        var contours: [[SIMD2<Float>]] = []
        var current: [SIMD2<Float>] = []
        func finish() {
            if let first = current.first, let last = current.last, first == last { current.removeLast() }
            var cleaned: [SIMD2<Float>] = []
            for p in current where cleaned.last != p { cleaned.append(p) }
            if cleaned.count >= 3 { contours.append(cleaned) }
            current = []
        }
        for element in elements {
            switch element {
            case .move(let p):
                finish()
                current = [p]
            case .line(let p):
                current.append(p)
            case .quad(let c, let end):
                guard let start = current.last else { current = [end]; continue }
                // A quadratic's second derivative is 2(start - 2c + end) throughout.
                let n = lineCount(secondDerivative: 2 * length(start - c * 2 + end), tolerance: tolerance)
                for step in 1...n {
                    let t = Float(step) / Float(n), u = 1 - t
                    current.append(start * (u * u) + c * (2 * u * t) + end * (t * t))
                }
            case .cubic(let c1, let c2, let end):
                guard let start = current.last else { current = [end]; continue }
                // A cubic's second derivative runs between 6(start - 2c1 + c2) and 6(c1 - 2c2 + end).
                let bend = max(length(start - c1 * 2 + c2), length(c1 - c2 * 2 + end))
                let n = lineCount(secondDerivative: 6 * bend, tolerance: tolerance)
                for step in 1...n {
                    let t = Float(step) / Float(n), u = 1 - t
                    current.append(start * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + end * (t * t * t))
                }
            case .close:
                finish()
            }
        }
        finish()
        return contours
    }
}

/// Glyphs placed in lines, as CoreText sets a string in a frame: the text's bottom left at the origin without a
/// frame, or the first line at the top of the frame with one.
struct TextLayout {

    /// A glyph where it's drawn, in metres.
    struct PlacedGlyph {
        var glyph: TextGlyphs.Glyph
        var origin: SIMD2<Float>
    }

    private(set) var glyphs: [PlacedGlyph] = []
    /// Metres per font unit.
    let scale: Float

    init(_ string: String, font: TextGlyphs.Font, size: Float, frame: CGRect, alignment: CTTextAlignment,
         lineBreakMode: CTLineBreakMode) {
        scale = size / font.unitsPerEM
        let hasFrame = frame.width > 0 || frame.height > 0
        let maxWidth: Float? = frame.width > 0 ? Float(frame.width) / scale : nil

        // Each line's glyphs and their pens' positions, in font units.
        struct Line {
            var glyphs: [(TextGlyphs.Glyph, Float)] = []
            var width: Float = 0
            var spaces = 0
            var endsParagraph = true
        }
        func set(_ scalars: [Unicode.Scalar]) -> Line {
            var line = Line()
            var pen: Float = 0
            var previous: UInt32?
            for scalar in scalars {
                guard let glyph = font.glyphs[scalar] ?? font.glyphs[" "] else { continue }
                if let previous { pen += font.kerning[SIMD2(previous, glyph.index)] ?? 0 }
                line.glyphs.append((glyph, pen))
                pen += glyph.advance
                previous = glyph.index
            }
            // Trailing spaces don't count toward the width.
            var visible = scalars.count
            while visible > 0, scalars[visible - 1] == " " { visible -= 1 }
            line.width = visible == 0 ? 0 : line.glyphs[visible - 1].1 + line.glyphs[visible - 1].0.advance
            line.spaces = scalars[..<visible].filter { $0 == " " }.count
            return line
        }
        func width(_ scalars: ArraySlice<Unicode.Scalar>) -> Float { set(Array(scalars)).width }

        var lines: [Line] = []
        for paragraph in string.split(separator: "\n", omittingEmptySubsequences: false) {
            let scalars = Array(paragraph.unicodeScalars)
            guard let maxWidth, width(scalars[...]) > maxWidth else {
                lines.append(set(scalars))
                continue
            }
            switch lineBreakMode {
            case .byWordWrapping, .byCharWrapping:
                var start = 0
                var broken: [Line] = []
                while start < scalars.count {
                    var end = start
                    // The most characters that fit, at least one.
                    while end < scalars.count, width(scalars[start...end]) <= maxWidth { end += 1 }
                    end = max(end, start + 1)
                    if end < scalars.count, lineBreakMode == .byWordWrapping,
                       let space = scalars[start..<end].lastIndex(of: " "), space > start {
                        end = space + 1
                    }
                    var line = set(Array(scalars[start..<end]))
                    line.endsParagraph = false
                    broken.append(line)
                    start = end
                    while start < scalars.count, scalars[start] == " ", lineBreakMode == .byWordWrapping { start += 1 }
                }
                if !broken.isEmpty { broken[broken.count - 1].endsParagraph = true }
                lines += broken
            case .byClipping:
                var end = scalars.count
                while end > 0, width(scalars[..<end]) > maxWidth { end -= 1 }
                lines.append(set(Array(scalars[..<end])))
            case .byTruncatingHead, .byTruncatingTail, .byTruncatingMiddle:
                let ellipsis: [Unicode.Scalar] = font.glyphs["…"] != nil ? ["…"] : [".", ".", "."]
                var keep = scalars.count
                func truncated(_ keep: Int) -> [Unicode.Scalar] {
                    switch lineBreakMode {
                    case .byTruncatingHead: return ellipsis + scalars[(scalars.count - keep)...]
                    case .byTruncatingMiddle:
                        let head = (keep + 1) / 2
                        return Array(scalars[..<head]) + ellipsis + scalars[(scalars.count - (keep - head))...]
                    default: return Array(scalars[..<keep]) + ellipsis
                    }
                }
                while keep > 0, width(truncated(keep)[...]) > maxWidth { keep -= 1 }
                lines.append(set(truncated(keep)))
            @unknown default:
                lines.append(set(scalars))
            }
        }

        let ascent = font.ascender, descent = font.descender, lineHeight = font.lineHeight
        let blockWidth = maxWidth ?? lines.map(\.width).max() ?? 0
        let frameTop = Float(frame.maxY) / scale, frameBottom = Float(frame.minY) / scale
        for (number, line) in lines.enumerated() {
            let baseline: Float
            if hasFrame {
                baseline = frameTop - ascent - Float(number) * lineHeight
                // Lines below the frame are left out.
                if frame.height > 0, baseline - descent < frameBottom - 0.001 * lineHeight { break }
            } else {
                baseline = descent + Float(lines.count - 1 - number) * lineHeight
            }
            var x: Float = 0
            var spacing: Float = 0
            switch alignment {
            case .center: x = (blockWidth - line.width) / 2
            case .right: x = blockWidth - line.width
            case .justified where !line.endsParagraph && line.spaces > 0:
                spacing = (blockWidth - line.width) / Float(line.spaces)
            default: break
            }
            var extra: Float = 0
            for (glyph, pen) in line.glyphs {
                let origin = SIMD2(x + pen + extra, baseline) * scale
                glyphs.append(PlacedGlyph(glyph: glyph, origin: origin + (hasFrame ? SIMD2(Float(frame.minX), 0) : .zero)))
                if glyph.index == font.glyphs[" "]?.index { extra += spacing }
            }
        }
    }
}

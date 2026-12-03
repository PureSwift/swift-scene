import Foundation
import SceneReality
import FreeTypeSwift
#if canImport(FontConfig)
import FontConfig
import CFontConfig
#endif
#if canImport(CoreText)
@_exported import CoreText
#endif

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public extension MeshResource {
    /// The font text is generated in, as RealityKit takes it.
    typealias Font = NSFont
}
#elseif canImport(UIKit)
public extension MeshResource {
    /// The font text is generated in, as RealityKit takes it.
    typealias Font = UIFont
}
#else
public extension MeshResource {

    /// The font text is generated in: what RealityKit takes as an `NSFont` or `UIFont`, here a FontConfig pattern and
    /// a size in points, which generated text takes as metres.
    struct Font: Hashable, Sendable {

        /// A FontConfig pattern: a family, such as `DejaVu Sans`, with styles after a colon, such as `:bold`.
        public var fontName: String

        public var pointSize: CGFloat

        /// The size text is generated at by default, as a Mac's.
        public static var systemFontSize: CGFloat { 13 }

        public static func systemFont(ofSize size: CGFloat) -> Font {
            Font(pattern: "sans-serif", size: size)
        }

        public static func boldSystemFont(ofSize size: CGFloat) -> Font {
            Font(pattern: "sans-serif:bold", size: size)
        }

        public static func monospacedSystemFont(ofSize size: CGFloat) -> Font {
            Font(pattern: "monospace", size: size)
        }

        /// The font FontConfig finds by a name; nil when it finds none.
        public init?(name: String, size: CGFloat) {
            self.init(pattern: name, size: size)
            guard FontFile.find(pattern: name) != nil else { return nil }
        }

        private init(pattern: String, size: CGFloat) {
            fontName = pattern
            pointSize = size
        }

        public func withSize(_ size: CGFloat) -> Font {
            Font(pattern: fontName, size: size)
        }
    }
}

/// How lines are aligned, as CoreText's.
public enum CTTextAlignment: UInt8, Sendable {
    case left = 0
    case right = 1
    case center = 2
    case justified = 3
    case natural = 4
}

/// How a line too long for its frame is broken, as CoreText's.
public enum CTLineBreakMode: UInt8, Sendable {
    case byWordWrapping = 0
    case byCharWrapping = 1
    case byClipping = 2
    case byTruncatingHead = 3
    case byTruncatingTail = 4
    case byTruncatingMiddle = 5
}
#endif

/// A font's file, the face in it, and the size text is made at.
struct FontFile: Hashable, Sendable {
    var path: String
    var index: Int
    var size: Float

    #if canImport(FontConfig)
    /// The file FontConfig matches a pattern to.
    static func find(pattern name: String) -> (path: String, index: Int)? {
        TextGlyphs.locked {
            guard let pattern = Pattern(name: name) else { return nil }
            let configuration = FontConfiguration.current
            _ = configuration.substitute(pattern: pattern, kind: FcMatchPattern)
            pattern.defaultSubstitutions()
            guard let match = configuration.match(pattern), let path = match.string(for: "file") else { return nil }
            return (path, Int(match.integer(for: "index") ?? 0))
        }
    }
    #else
    static func find(pattern name: String) -> (path: String, index: Int)? { nil }
    #endif

    #if canImport(CoreText)
    /// The file a CoreText font is read from, and its face there, found by the face's family and style.
    init?(_ font: MeshResource.Font) {
        let ctFont = font as CTFont
        let size = Float(CTFontGetSize(ctFont))
        if let url = CTFontCopyAttribute(ctFont, kCTFontURLAttribute) as? URL {
            let family = CTFontCopyFamilyName(ctFont) as String
            let style = CTFontCopyName(ctFont, kCTFontStyleNameKey).map { $0 as String }
            self.init(path: url.path, index: Self.faceIndex(in: url.path, family: family, style: style), size: size)
            return
        }
        guard let found = Self.find(pattern: CTFontCopyFamilyName(ctFont) as String) else { return nil }
        self.init(path: found.path, index: found.index, size: size)
    }

    /// The face in a file, such as a collection, with a family and style: the first when none matches.
    private static func faceIndex(in path: String, family: String, style: String?) -> Int {
        TextGlyphs.locked {
            guard let library = TextGlyphs.library, let first = try? library.face(path: path), first.faceCount > 1 else {
                return 0
            }
            for index in 0..<first.faceCount {
                guard let face = try? library.face(path: path, index: index) else { continue }
                if face.familyName == family, style == nil || face.styleName == style { return index }
            }
            return 0
        }
    }
    #else
    init?(_ font: MeshResource.Font) {
        guard let found = Self.find(pattern: font.fontName) else { return nil }
        self.init(path: found.path, index: found.index, size: Float(font.pointSize))
    }
    #endif

    init(path: String, index: Int, size: Float) {
        self.path = path
        self.index = index
        self.size = size
    }
}

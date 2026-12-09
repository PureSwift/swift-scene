import SceneCore
import SceneGraph

// A scene baked: what a `Scene` holds once a model's been decoded, written so it reads back without a format's
// decoder, and without Foundation. `scene-convert --baked` writes it when an app is built; a guest, or any app, reads
// it with `Scene(archive:)`.
//
// The layout, little-endian, every field a fixed width and every list its count first:
//
// | Section | Holds |
// |---|---|
// | header | the magic `SCNA` and the format version |
// | strings | every name and string, once each; others refer to them by index, 0 for none |
// | materials | each `MaterialDescriptor`, shared by index |
// | geometries | each geometry's name, its primitive or its `MeshBuffer` (planar streams, then 16- or 32-bit indices, submeshes and bounds), and its materials by index |
// | nodes | the tree depth-first from the root: parent index, name, transform and pivot, visibility, order, which geometry, its camera and its light |
// | constraints | each node's look-at, distance, billboard and acceleration constraints, targets by node index |
// | scene | the background and whether it's paused |
//
// What a scene runs rather than holds isn't kept: its systems, running actions and clock. Neither are closures
// (`TransformConstraint`) or particle systems, which `archive()` refuses.

/// Why a scene couldn't be archived, or an archive read.
public enum SceneArchiveError: Error, Hashable, Sendable {
    /// The bytes don't start as an archive does.
    case notAnArchive
    /// An archive of another format version: one written by another swift-scene, to be baked again.
    case version(UInt32)
    /// The archive ends before what it says it holds; `offset` is where reading stopped.
    case truncated(offset: Int)
    /// A value that can't be what it says: an index past its list, a range past its mesh, an unknown kind.
    case invalid(String, offset: Int)
    /// Something in the scene the format can't hold, met while archiving.
    case unsupported(String)
}

extension SceneArchiveError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notAnArchive: "Not a scene archive"
        case .version(let version): "A scene archive of format \(version); this swift-scene reads \(SceneArchiveFormat.version)"
        case .truncated(let offset): "The scene archive ends early, at byte \(offset)"
        case .invalid(let what, let offset): "The scene archive is damaged at byte \(offset): \(what)"
        case .unsupported(let what): "A scene archive can't hold \(what)"
        }
    }
}

/// The archive's magic and version.
public enum SceneArchiveFormat {

    /// `SCNA`.
    public static let magic: [UInt8] = [0x53, 0x43, 0x4E, 0x41]

    /// Raised whenever the layout changes: an archive of another version is refused, not misread.
    public static let version: UInt32 = 1
}

public extension Scene {

    /// The scene as an archive's bytes. Shared geometries and materials stay shared.
    func archive() throws(SceneArchiveError) -> [UInt8] {
        var encoder = ArchiveEncoder()
        try encoder.encode(self)
        return encoder.finish()
    }

    /// The scene an archive holds. Damage is an error, never a crash.
    convenience init(archive bytes: [UInt8]) throws(SceneArchiveError) {
        self.init()
        try ArchiveDecoder.decode(bytes, into: self)
    }
}

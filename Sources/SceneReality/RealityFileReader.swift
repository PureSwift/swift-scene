#if canImport(ObjectiveC)
import Foundation

/// What reads `.reality` files, whose format isn't published: `SceneRealityAppleLoading`, through Apple's RealityKit,
/// where an app links it.
@MainActor
package protocol RealityFileReader: AnyObject {
    init()
    /// Reads a file into an entity, giving its own name for it.
    func read(_ url: URL, into entity: Entity) throws -> String
}

extension Entity {

    /// The linked reader's class, by its name in Objective-C, so that it's found without being asked for; nil on systems
    /// before those it's for.
    private nonisolated static var realityFileReaderClass: AnyClass? {
        guard #available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *) else { return nil }
        return NSClassFromString("SceneRealityAppleFileReader")
    }

    nonisolated static var hasRealityFileReader: Bool { realityFileReaderClass != nil }

    static var realityFileReader: (any RealityFileReader)? {
        (realityFileReaderClass as? any RealityFileReader.Type)?.init()
    }
}
#endif

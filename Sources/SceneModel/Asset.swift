#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
import SceneUSD

/// The top-level objects of a scene and its timing (`MDLAsset`). Loading and saving files is Phase 3 of the plan.
public final class ModelAsset: Sequence {

    public private(set) var objects: [ModelObject] = []
    /// The file it was loaded from.
    public var url: URL?
    /// Finds the files the asset refers to.
    public var resolver: (any ModelAssetResolver)?
    public var startTime: Double = 0
    public var endTime: Double = 0
    public var frameInterval: Double = 0
    public var upAxis = SIMD3<Float>(0, 1, 0)
    /// Animations that aren't part of the hierarchy, such as the joint animations a USD file's skeletons play.
    public var animations: any ModelObjectContainerComponent = ModelObjectContainer()
    /// The USDZ packages the asset was loaded from, by path, where `loadTextures` finds the textures they hold.
    var packages: [String: USDZArchive] = [:]
    /// Makes the buffers of meshes the asset loads.
    public let bufferAllocator: any ModelMeshBufferAllocator

    public init(bufferAllocator: (any ModelMeshBufferAllocator)? = nil) {
        self.bufferAllocator = bufferAllocator ?? ModelDataAllocator()
    }

    public var count: Int { objects.count }

    public subscript(index: Int) -> ModelObject? {
        objects.indices.contains(index) ? objects[index] : nil
    }

    public func add(_ object: ModelObject) {
        objects.append(object)
    }

    public func remove(_ object: ModelObject) {
        objects.removeAll { $0 === object }
    }

    public func makeIterator() -> IndexingIterator<[ModelObject]> {
        objects.makeIterator()
    }

    /// The object at a path of names, `/a/b`. As in Model I/O, the leading slashes are optional (`a/b` and `//a/b`
    /// are the same path), and so is a trailing one after the top-level name (`/a/`).
    public func object(atPath path: String) -> ModelObject? {
        let names = path.drop { $0 == "/" }.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = names.first, !first.isEmpty, let top = objects.first(where: { $0.name == first }) else { return nil }
        return names.count > 1 && !names[1].isEmpty ? top.object(atPath: String(names[1])) : top
    }

    /// Every object of `type`, top-level ones included, depth first, parents before children.
    public func childObjects<Object: ModelObject>(of type: Object.Type) -> [Object] {
        var result: [Object] = []
        for object in objects {
            if let match = object as? Object { result.append(match) }
            result += object.childObjects(of: type)
        }
        return result
    }

    /// The bounds of every mesh at time 0.
    public var boundingBox: BoundingBox { boundingBox(at: 0) }

    /// The bounds of every mesh (`boundingBoxAtTime:`); `ModelMesh.emptyBoundingBox` without one.
    ///
    /// As in Model I/O, a mesh's bounds go through the transforms on its path in reverse: its own first, then its
    /// parent's, and so on to the top. That is the true placement only when the transforms commute, as translations
    /// do.
    public func boundingBox(at time: Double) -> BoundingBox {
        var bounds = BoundsAccumulator()
        func visit(_ object: ModelObject, _ parent: Matrix4x4) {
            let matrix = object.localTransform(at: time) * parent
            if let mesh = object as? ModelMesh { bounds.add(mesh.boundingBox, transformedBy: matrix) }
            for child in object.childList { visit(child, matrix) }
        }
        for object in objects { visit(object, .identity) }
        return bounds.box ?? ModelMesh.emptyBoundingBox
    }
}

import Foundation
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

/// Which hits a search gives back, as SceneKit's.
public enum SCNHitTestSearchMode: Int, Sendable {
    /// The nearest hit only.
    case closest = 0
    /// Every hit.
    case all = 1
    /// The first hit found, wherever it is.
    case any = 2
}

/// An option for a hit test, as SceneKit's.
///
/// Values are Swift's or Foundation's: `Bool`s, `Int`s, an `SCNNode` for `rootNode`, and an `SCNHitTestSearchMode`
/// or its raw value for `searchMode`.
public struct SCNHitTestOption: RawRepresentable, Hashable, Sendable {

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Whether faces turned away from the ray are passed by, except on double-sided materials. True by default.
    public static let backFaceCulling = SCNHitTestOption(rawValue: "backFaceCulling")
    /// Whether nodes are hit by their bounding boxes rather than their geometry. False by default.
    public static let boundingBoxOnly = SCNHitTestOption(rawValue: "boundingBoxOnly")
    /// The categories nodes must share to be hit. All by default.
    public static let categoryBitMask = SCNHitTestOption(rawValue: "categoryBitMask")
    /// Whether a renderer's hits lie between the camera's near and far planes. True by default.
    public static let clipToZRange = SCNHitTestOption(rawValue: "clipToZRange")
    /// Searches as `SCNHitTestSearchMode.any` does, when true.
    public static let firstFoundOnly = SCNHitTestOption(rawValue: "firstFoundOnly")
    /// Whether only the root node of the search is tested. False by default.
    public static let ignoreChildNodes = SCNHitTestOption(rawValue: "ignoreChildNodes")
    /// Whether hidden nodes, and those below them, are passed by. True by default.
    public static let ignoreHiddenNodes = SCNHitTestOption(rawValue: "ignoreHiddenNodes")
    /// Kept for SceneKit's code: lights are never hit.
    public static let ignoreLightArea = SCNHitTestOption(rawValue: "ignoreLightArea")
    /// The node a renderer's search starts from, rather than the scene's root.
    public static let rootNode = SCNHitTestOption(rawValue: "rootNode")
    /// Which hits come back: `SCNHitTestSearchMode.closest` by default.
    public static let searchMode = SCNHitTestOption(rawValue: "searchMode")
    /// Whether hits come back nearest first. True by default.
    public static let sortResults = SCNHitTestOption(rawValue: "sortResults")
}

/// Where a hit test met a node, as SceneKit's `SCNHitTestResult`.
public final class SCNHitTestResult: NSObject {

    public let node: SCNNode

    /// The geometry element met: its index in the geometry's elements.
    public let geometryIndex: Int

    /// The triangle met, counted within its element; 0 for a bounding box.
    public let faceIndex: Int

    public let simdLocalCoordinates: SIMD3<Float>

    /// The surface's normal there, in the node's space: the vertex normals' blend where the mesh has them.
    public let simdLocalNormal: SIMD3<Float>

    /// The node's transform in the scene when it was hit.
    public let simdModelTransform: simd_float4x4

    /// The bone that moves the point hit the most; nil for a mesh without a skinner, or a bounding box.
    public let boneNode: SCNNode?

    /// How far along the ray it was hit, for sorting.
    let distance: Float

    /// Texture coordinates there, by mapping channel.
    private let coordinates: (Int) -> SIMD2<Float>?

    /// A result; modules built on SceneSCN make them too, as SceneSCNPhysics's ray tests do.
    package init(
        node: SCNNode,
        geometryIndex: Int,
        faceIndex: Int,
        localCoordinates: SIMD3<Float>,
        localNormal: SIMD3<Float>,
        modelTransform: Matrix4x4,
        distance: Float,
        boneNode: SCNNode? = nil,
        coordinates: @escaping (Int) -> SIMD2<Float>?
    ) {
        self.node = node
        self.geometryIndex = geometryIndex
        self.faceIndex = faceIndex
        self.simdLocalCoordinates = localCoordinates
        self.simdLocalNormal = localNormal
        self.simdModelTransform = modelTransform
        self.distance = distance
        self.boneNode = boneNode
        self.coordinates = coordinates
        super.init()
    }

    public var localCoordinates: SCNVector3 { SCNVector3(simdLocalCoordinates) }

    public var localNormal: SCNVector3 { SCNVector3(simdLocalNormal) }

    public var modelTransform: SCNMatrix4 { SCNMatrix4(simdModelTransform) }

    public var simdWorldCoordinates: SIMD3<Float> {
        simdModelTransform.transformPoint(simdLocalCoordinates)
    }

    public var worldCoordinates: SCNVector3 { SCNVector3(simdWorldCoordinates) }

    /// The normal in the scene's space, through the transform's inverse transpose so a non-uniform scale bends it right.
    public var simdWorldNormal: SIMD3<Float> {
        let model = simdModelTransform
        guard let inverse = model.inverted else { return simdLocalNormal }
        let n = simdLocalNormal
        // The inverse's transpose times the normal: each row of the inverse's upper 3×3, read as a column.
        let world = SIMD3<Float>(
            inverse[row: 0, column: 0] * n.x + inverse[row: 1, column: 0] * n.y + inverse[row: 2, column: 0] * n.z,
            inverse[row: 0, column: 1] * n.x + inverse[row: 1, column: 1] * n.y + inverse[row: 2, column: 1] * n.z,
            inverse[row: 0, column: 2] * n.x + inverse[row: 1, column: 2] * n.y + inverse[row: 2, column: 2] * n.z
        )
        return world.length > 0 ? world.normalized : simdLocalNormal
    }

    public var worldNormal: SCNVector3 { SCNVector3(simdWorldNormal) }

    /// The texture coordinates there for a mapping channel; zero where the mesh has none, or for a bounding box.
    public func textureCoordinates(withMappingChannel channel: Int) -> CGPoint {
        guard let uv = coordinates(channel) else { return .zero }
        return CGPoint(x: CGFloat(uv.x), y: CGFloat(uv.y))
    }

    public override var description: String {
        "SCNHitTestResult(\(node), geometryIndex: \(geometryIndex), faceIndex: \(faceIndex), world: \(simdWorldCoordinates))"
    }
}

// MARK: - Searching

/// A hit test's options, read once.
struct SCNHitTester {

    var mode: SCNHitTestSearchMode = .closest
    var sorts = true
    var backFaceCulling = true
    var boundingBoxOnly = false
    var ignoresChildNodes = false
    var ignoresHiddenNodes = true
    var clipsToZRange = true
    var categoryBitMask = Int.max
    var rootNode: SCNNode?

    init(_ options: [SCNHitTestOption: Any]?) {
        guard let options else { return }
        func flag(_ key: SCNHitTestOption) -> Bool? {
            switch options[key] {
            case let value as Bool: value
            case let value as Int: value != 0
            case let value as NSNumber: value.boolValue
            default: nil
            }
        }
        if let value = flag(.sortResults) { sorts = value }
        if let value = flag(.backFaceCulling) { backFaceCulling = value }
        if let value = flag(.boundingBoxOnly) { boundingBoxOnly = value }
        if let value = flag(.ignoreChildNodes) { ignoresChildNodes = value }
        if let value = flag(.ignoreHiddenNodes) { ignoresHiddenNodes = value }
        if let value = flag(.clipToZRange) { clipsToZRange = value }
        switch options[.searchMode] {
        case let value as SCNHitTestSearchMode: mode = value
        case let value as Int: mode = SCNHitTestSearchMode(rawValue: value) ?? .closest
        case let value as NSNumber: mode = SCNHitTestSearchMode(rawValue: value.intValue) ?? .closest
        default: break
        }
        if flag(.firstFoundOnly) == true { mode = .any }
        switch options[.categoryBitMask] {
        case let value as Int: categoryBitMask = value
        case let value as UInt: categoryBitMask = Int(bitPattern: value)
        case let value as NSNumber: categoryBitMask = value.intValue
        default: break
        }
        rootNode = options[.rootNode] as? SCNNode
    }

    /// The hits along a ray in the scene's space, between `range`'s distances in the ray's direction's lengths, of
    /// `root` and the nodes below it.
    func search(_ ray: Ray, from root: SCNNode, in range: ClosedRange<Float>) -> [SCNHitTestResult] {
        root.poseGeometries()
        var results: [SCNHitTestResult] = []
        var done = false
        visit(root, ray: ray, range: range, results: &results, done: &done)
        if mode == .closest, let nearest = results.min(by: { $0.distance < $1.distance }) {
            return [nearest]
        }
        return sorts ? results.sorted { $0.distance < $1.distance } : results
    }

    private func visit(_ node: SCNNode, ray: Ray, range: ClosedRange<Float>, results: inout [SCNHitTestResult], done: inout Bool) {
        guard !done, !(ignoresHiddenNodes && node.isHidden) else { return }
        if node.categoryBitMask & categoryBitMask != 0 {
            test(node, ray: ray, range: range, results: &results)
            if mode == .any, !results.isEmpty {
                done = true
                return
            }
        }
        guard !ignoresChildNodes else { return }
        for child in node.childNodes {
            visit(child, ray: ray, range: range, results: &results, done: &done)
        }
    }

    /// Adds where the ray meets the node's geometry.
    private func test(_ node: SCNNode, ray: Ray, range: ClosedRange<Float>, results: inout [SCNHitTestResult]) {
        guard let geometry = node.sceneGraphNode.geometry else { return }
        let world = node.sceneGraphNode.worldTransform
        guard let inverse = world.inverted else { return }
        // In the node's space the direction isn't normalized, so distances along the ray carry over unchanged.
        let local = ray.transformed(by: inverse)
        let mesh = geometry.mesh
        guard let entry = local.intersection(with: mesh.bounds), entry <= range.upperBound else { return }

        if boundingBoxOnly {
            guard entry >= range.lowerBound else { return }
            let point = local.point(at: entry)
            results.append(SCNHitTestResult(
                node: node, geometryIndex: 0, faceIndex: 0,
                localCoordinates: point, localNormal: Self.boxNormal(at: point, of: mesh.bounds),
                modelTransform: world, distance: entry, coordinates: { _ in nil }
            ))
            return
        }

        let positions = mesh.positions
        let normals = mesh.stream(.normal)
        let materials = geometry.materials
        // A ray through an edge meets both triangles that share it: one hit a point.
        var distances: [Float] = []
        for (submeshIndex, submesh) in mesh.submeshes.enumerated() {
            let material = materials[max(submesh.materialIndex, 0) % materials.count]
            let frontOnly = backFaceCulling && !material.descriptor.isDoubleSided
            for (faceIndex, corners) in mesh.triangles(in: submesh).enumerated() {
                let triangle = Triangle(positions[corners.x], positions[corners.y], positions[corners.z])
                guard let hit = triangle.intersect(local, minimum: range.lowerBound, maximum: range.upperBound,
                                                   frontOnly: frontOnly) else { continue }
                let tolerance = 1e-5 * max(1, abs(hit.distance))
                guard !distances.contains(where: { abs($0 - hit.distance) <= tolerance }) else { continue }
                distances.append(hit.distance)
                let weights = SIMD3(1 - hit.barycentric.x - hit.barycentric.y, hit.barycentric.x, hit.barycentric.y)
                var normal = triangle.crossProduct
                if let normals, normals.componentCount >= 3 {
                    func n(_ v: Int) -> SIMD3<Float> {
                        let base = v * normals.componentCount
                        return SIMD3(normals.data[base], normals.data[base + 1], normals.data[base + 2])
                    }
                    let blended = n(corners.x) * weights.x + n(corners.y) * weights.y + n(corners.z) * weights.z
                    if blended.length > 0 { normal = blended }
                }
                results.append(SCNHitTestResult(
                    node: node, geometryIndex: submeshIndex, faceIndex: faceIndex,
                    localCoordinates: triangle.point(at: hit.barycentric),
                    localNormal: normal.length > 0 ? normal.normalized : SIMD3(0, 0, 1),
                    modelTransform: world, distance: hit.distance,
                    boneNode: node.skinner?.bone(moving: corners, weights: weights),
                    coordinates: { channel in
                        guard let stream = mesh.stream(.textureCoordinate(channel)), stream.componentCount >= 2 else { return nil }
                        func uv(_ v: Int) -> SIMD2<Float> {
                            let base = v * stream.componentCount
                            return SIMD2(stream.data[base], stream.data[base + 1])
                        }
                        return uv(corners.x) * weights.x + uv(corners.y) * weights.y + uv(corners.z) * weights.z
                    }
                ))
                if mode == .any { return }
            }
        }
    }

    /// The outward normal of the box face nearest a point on it.
    static func boxNormal(at point: SIMD3<Float>, of box: BoundingBox) -> SIMD3<Float> {
        var best = SIMD3<Float>(0, 0, 1), nearest = Float.infinity
        for axis in 0..<3 {
            for (bound, sign) in [(box.min[axis], Float(-1)), (box.max[axis], Float(1))] {
                let gap = abs(point[axis] - bound)
                if gap < nearest {
                    nearest = gap
                    best = .zero
                    best[axis] = sign
                }
            }
        }
        return best
    }
}

// MARK: - Nodes

extension SCNNode {

    /// What a segment between two points in the node's space meets, in the node and those below it.
    public func hitTestWithSegment(from pointA: SCNVector3, to pointB: SCNVector3,
                                   options: [String: Any]? = nil) -> [SCNHitTestResult] {
        let world = sceneGraphNode.worldTransform
        let start = world.transformPoint(SIMD3(pointA)), end = world.transformPoint(SIMD3(pointB))
        let tester = SCNHitTester(options.map { Dictionary(uniqueKeysWithValues: $0.map { (SCNHitTestOption(rawValue: $0.key), $0.value) }) })
        return tester.search(Ray(origin: start, direction: end - start), from: self, in: 0...1)
    }
}

// MARK: - Renderers

extension SCNRenderer {

    /// The view and projection frames are drawn with at a viewport's size.
    func camera(forViewport size: CGSize) -> CameraUniforms? {
        guard let scene, size.width > 0, size.height > 0 else { return nil }
        return scene.sceneGraphScene.cameraUniforms(pointOfView: pointOfView?.sceneGraphNode,
                                                    aspectRatio: Float(size.width / size.height))
    }

    /// A point in the scene on a viewport of a size: x and y in points from its top left, z its depth from 0 at the
    /// near plane to 1 at the far one.
    func projectPoint(_ point: SIMD3<Float>, viewport size: CGSize) -> SIMD3<Float> {
        guard let camera = camera(forViewport: size) else { return .zero }
        let clip = camera.viewProjectionMatrix * SIMD4(point, 1)
        guard clip.w != 0 else { return .zero }
        let ndc = clip.xyz / clip.w
        return SIMD3(
            (ndc.x + 1) / 2 * Float(size.width),
            (1 - ndc.y) / 2 * Float(size.height),
            (ndc.z + 1) / 2
        )
    }

    /// The point in the scene a viewport point is at: `projectPoint`'s inverse.
    func unprojectPoint(_ point: SIMD3<Float>, viewport size: CGSize) -> SIMD3<Float> {
        guard let camera = camera(forViewport: size), let inverse = camera.viewProjectionMatrix.inverted else { return .zero }
        let ndc = SIMD4<Float>(
            point.x / Float(size.width) * 2 - 1,
            1 - point.y / Float(size.height) * 2,
            point.z * 2 - 1,
            1
        )
        let world = inverse * ndc
        return world.w != 0 ? world.xyz / world.w : world.xyz
    }

    /// The nodes under a viewport point.
    func hitTest(_ point: CGPoint, options: [SCNHitTestOption: Any]?, viewport size: CGSize) -> [SCNHitTestResult] {
        guard let scene else { return [] }
        let tester = SCNHitTester(options)
        let x = Float(point.x), y = Float(point.y)
        let near = unprojectPoint(SIMD3(x, y, 0), viewport: size)
        let far = unprojectPoint(SIMD3(x, y, 1), viewport: size)
        guard far != near else { return [] }
        // From the near plane, to the far one when clipped.
        let range: ClosedRange<Float> = tester.clipsToZRange ? 0...1 : 0...Float.greatestFiniteMagnitude
        return tester.search(Ray(origin: near, direction: far - near), from: tester.rootNode ?? scene.rootNode, in: range)
    }

    /// Whether any of a node's geometry, or that of those below it, is inside the frustum seen from a node.
    func isNode(_ node: SCNNode, insideFrustumOf pointOfView: SCNNode, viewport size: CGSize) -> Bool {
        guard let scene, size.width > 0, size.height > 0 else { return false }
        node.poseGeometries()
        let frustum = scene.sceneGraphScene.cameraUniforms(pointOfView: pointOfView.sceneGraphNode,
                                                           aspectRatio: Float(size.width / size.height)).frustum
        let bounds = node.sceneGraphNode.hierarchyBoundingBox
        guard !bounds.isEmpty else { return false }
        return frustum.intersects(bounds.transformed(by: node.sceneGraphNode.worldTransform))
    }

    /// The nodes with geometry inside the frustum seen from a node, depth first.
    func nodesInsideFrustum(of pointOfView: SCNNode, viewport size: CGSize) -> [SCNNode] {
        guard let scene, size.width > 0, size.height > 0 else { return [] }
        scene.rootNode.poseGeometries()
        let frustum = scene.sceneGraphScene.cameraUniforms(pointOfView: pointOfView.sceneGraphNode,
                                                           aspectRatio: Float(size.width / size.height)).frustum
        var inside: [SCNNode] = []
        scene.rootNode.enumerateHierarchy { node, _ in
            guard let geometry = node.sceneGraphNode.geometry, !node.isHidden else { return }
            if frustum.intersects(geometry.mesh.bounds.transformed(by: node.sceneGraphNode.worldTransform)) {
                inside.append(node)
            }
        }
        return inside
    }
}

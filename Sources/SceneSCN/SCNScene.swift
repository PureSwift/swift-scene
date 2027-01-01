import Foundation
import SceneCore
import SceneFormats
import SceneGraph
import SceneUSD

/// Options for reading a scene file, as SceneKit's. None change how swift-scene reads one yet.
public struct SCNSceneSourceLoadingOption: RawRepresentable, Hashable, Sendable {

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public enum SCNSceneSource {
    public typealias LoadingOption = SCNSceneSourceLoadingOption
}

/// A scene, as SceneKit's `SCNScene`, over a SceneGraph `Scene`: a tree of nodes, and what is drawn behind them.
///
/// Fog is kept but not drawn.
public final class SCNScene: NSObject {

    /// The scene in swift-scene's terms, for a renderer.
    public let sceneGraphScene: Scene

    public let rootNode: SCNNode

    /// What is drawn behind everything: a colour, a cube map drawn as a skybox, which `contentsTransform` turns, or any
    /// other image, stretched over the view.
    ///
    /// A cube map is, as in SceneKit, an array of six square images of one size (right, left, top, bottom, front and
    /// back), an image of the six in a row or a column, or a latitude and longitude image twice as wide as it's tall.
    /// An image here or in the array can also be a file: its URL, its path, or its name in the main bundle.
    public let background: SCNMaterialProperty

    /// The cube map, as `background` takes one, that lights the scene's physically based materials, and those alone.
    /// While there is one, a renderer adds no default lighting. As in SceneKit, a colour or any other image gives no
    /// light, and `contentsTransform` doesn't turn it.
    public let lightingEnvironment: SCNMaterialProperty

    /// What each property's contents were last read as.
    private var backgroundContents = EnvironmentContents()
    private var lightingContents = EnvironmentContents()

    /// Nodes of their own for systems added to the scene, in the SceneGraph tree but not the SceneKit one.
    var particleEmitters: [SCNNode] = []

    public override convenience init() {
        self.init(wrapping: Scene())
        // As SceneKit's: no background of its own, so a view's background colour shows.
        background.contents = nil
    }

    /// The SceneKit face of a SceneGraph scene and its nodes, which it shares.
    public init(wrapping scene: Scene) {
        sceneGraphScene = scene
        rootNode = SCNNode(wrapping: scene.rootNode)
        background = SCNMaterialProperty(scene.background)
        lightingEnvironment = SCNMaterialProperty(MaterialProperty())
        super.init()
        background.didChange = { [unowned self] _ in
            updateBackground()
        }
        lightingEnvironment.didChange = { [unowned self] _ in
            updateLightingEnvironment()
        }
        if case .texture = scene.background.contents, scene.skybox == nil { updateBackground() }
        scene.systems.append(AnimationSystem(root: rootNode, scene: self))
    }

    // MARK: Hooks

    private static let hookLock = NSLock()

    private nonisolated(unsafe) static var hooks: [String: (SCNScene) -> Void] = [:]

    /// Runs code of a module built on SceneSCN with every scene's updates, as its animations move on, under a key of the
    /// module's own: SceneSCNPhysics gives a scene with bodies its world this way. Setting a key again replaces its code.
    package static func setUpdateHook(_ key: String, _ hook: @escaping (SCNScene) -> Void) {
        hookLock.lock()
        defer { hookLock.unlock() }
        hooks[key] = hook
    }

    fileprivate func runUpdateHooks() {
        Self.hookLock.lock()
        let hooks = Array(Self.hooks.values)
        Self.hookLock.unlock()
        for hook in hooks {
            hook(self)
        }
    }

    /// Reads a scene file: USD (`.usdz`, `.usda`, `.usdc`, `.usd`), glTF, Collada, `.scn`, OBJ, 3DMF, PLY or STL.
    /// A USD stage's animation plays on the first node read, under the key `"animation"`; a glTF file's are there too,
    /// under their names, and the first of them plays. Skinned and morphed meshes get an `SCNSkinner` and an
    /// `SCNMorpher`, and a USD skeleton a node for each joint.
    public convenience init(url: URL, options: [SCNSceneSource.LoadingOption: Any]? = nil) throws {
        let loaded: Scene
        switch url.pathExtension.lowercased() {
        case "usdz", "usda", "usdc", "usd":
            let base = url.deletingLastPathComponent()
            let decoder = USDSceneDecoder(resourceLoader: { uri throws(SceneFormatError) in
                guard let reference = URL(string: uri, relativeTo: base), reference.isFileURL else {
                    throw .unsupported("Only local file resources are supported: \(uri)")
                }
                do { return [UInt8](try Data(contentsOf: reference)) }
                catch { throw .malformed("Cannot read \(reference.path): \(error)", offset: nil) }
            })
            loaded = try decoder.decodeScene([UInt8](Data(contentsOf: url)))
        default:
            loaded = try SceneAssetFile(url: url).load()
        }
        self.init()
        adopt(loaded)
    }

    /// Reads a scene file from the main bundle, by its name with its extension.
    public convenience init?(named name: String) {
        let file = name as NSString
        guard let url = Bundle.main.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension) else {
            return nil
        }
        do { try self.init(url: url) } catch { return nil }
    }

    /// Moves a read scene's nodes into this one. The file's root carries its units and up axis, which SceneKit gives
    /// the top-level nodes, so each takes the root's transform; its skins become skinners and morphers, and its
    /// animations players.
    private func adopt(_ loaded: Scene) {
        // Taken first, as skeletons get their joints' nodes here.
        let rigs = SCNFileRigs(loaded)
        let rootTransform = loaded.rootNode.transform
        let nodes = loaded.rootNode.children
        var wrapper = SCNNode.Wrapper()
        var first: SCNNode?
        for node in nodes {
            node.removeFromParent()
            if rootTransform != .identity { node.transform = rootTransform * node.transform }
            let wrapped = SCNNode(wrapping: node, with: &wrapper)
            rootNode.addChildNode(wrapped)
            first = first ?? wrapped
        }
        if case .texture = loaded.background.contents {
            background.copyState(from: SCNMaterialProperty(loaded.background))
        } else {
            sceneGraphScene.background = loaded.background
        }
        rigs.attach(below: rootNode)
        for case let runtime as GLTFSceneRuntime in loaded.systems {
            runtime.loops = false
            for (index, duration) in runtime.animationDurations.enumerated() where duration > 0 && duration.isFinite {
                let animation = SCNAnimation(duration: TimeInterval(duration)) { [runtime] time in
                    runtime.animationIndex = index
                    runtime.time = Float(time)
                    runtime.update(loaded, by: .zero)
                    rigs.drawWeights()
                }
                guard let first else { continue }
                let name = runtime.animationNames[index]
                let player = SCNAnimationPlayer(animation: animation)
                first.addAnimationPlayer(player, forKey: first.animationKeys.contains(name) ? "\(name)-\(index)" : name)
                // They all move the same nodes, so only the first plays.
                if index == 0 { player.play() }
            }
        }
        for case let runtime as USDSceneRuntime in loaded.systems {
            let duration = (runtime.endTimeCode - runtime.startTimeCode) / runtime.timeCodesPerSecond
            guard duration > 0, duration.isFinite, let first else { continue }
            runtime.loops = false
            let animation = SCNAnimation(duration: duration) { [runtime] time in
                runtime.time = time
                try? runtime.apply(at: runtime.timeCode)
                rigs.drawWeights()
            }
            let player = SCNAnimationPlayer(animation: animation)
            first.addAnimationPlayer(player, forKey: first.animationKeys.isEmpty ? "animation" : nil)
            // SceneKit plays what it reads.
            player.play()
        }
        rootNode.poseGeometries()
    }

    /// A paused scene's animations and actions wait.
    public var isPaused: Bool {
        get { sceneGraphScene.isPaused }
        set { sceneGraphScene.isPaused = newValue }
    }

    // Kept, not drawn.
    public var fogStartDistance: CGFloat = 0
    public var fogEndDistance: CGFloat = 0
    public var fogDensityExponent: CGFloat = 1
    public var fogColor: Any = SIMD4<Float>(1, 1, 1, 1)

    private func updateBackground() {
        backgroundContents.read(background, sharing: lightingContents)
        var property = background.materialProperty
        sceneGraphScene.skybox = backgroundContents.map.map {
            EnvironmentLighting(map: $0, intensity: property.intensity,
                                rotation: Self.rotation(of: property.contentsTransform) * backgroundContents.rotation)
        }
        // A file's image as it was read; one that can't be is no background.
        if case .texture = property.contents {
            property.contents = backgroundContents.images.first.map { .texture(.image($0)) } ?? .none
        }
        sceneGraphScene.background = property
    }

    private func updateLightingEnvironment() {
        lightingContents.read(lightingEnvironment, sharing: backgroundContents)
        sceneGraphScene.lightingEnvironment = lightingContents.map.map {
            EnvironmentLighting(map: $0, intensity: lightingEnvironment.materialProperty.intensity,
                                rotation: lightingContents.rotation)
        }
    }

    /// How a transform turns, without its scale.
    private static func rotation(of transform: Matrix4x4) -> Quaternion {
        guard transform != .identity else { return .identity }
        let (x, y, z, _) = transform.columns
        guard x.xyz.length > 0, y.xyz.length > 0, z.xyz.length > 0 else { return .identity }
        return Quaternion(rotationMatrix: Matrix4x4(SIMD4(x.xyz.normalized, 0), SIMD4(y.xyz.normalized, 0),
                                                    SIMD4(z.xyz.normalized, 0), SIMD4(0, 0, 0, 1)))
    }
}

/// Moves a scene's animation players on with the scene.
final class AnimationSystem: SceneSystem {

    weak var root: SCNNode?

    weak var owner: SCNScene?

    init(root: SCNNode, scene: SCNScene) {
        self.root = root
        self.owner = scene
    }

    func update(_ scene: Scene, by delta: Duration) {
        owner?.runUpdateHooks()
        let (seconds, attoseconds) = delta.components
        root?.advanceAnimations(by: Double(seconds) + Double(attoseconds) * 1e-18)
        root?.poseGeometries()
    }
}

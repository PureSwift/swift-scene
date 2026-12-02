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
/// `lightingEnvironment` lights the scene as an ambient light of the environment's average colour, until swift-scene
/// lights from environment maps. Fog is kept but not drawn.
public final class SCNScene: NSObject {

    /// The scene in swift-scene's terms, for a renderer.
    public let sceneGraphScene: Scene

    public let rootNode: SCNNode

    /// A colour or an image drawn behind everything.
    public let background: SCNMaterialProperty

    /// What lights the scene from all around; see the type's notes.
    public let lightingEnvironment: SCNMaterialProperty

    /// The ambient light standing in for `lightingEnvironment`, in the SceneGraph tree but not the SceneKit one.
    private let environmentLight = Node(name: "lightingEnvironment")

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
        background.didChange = { [unowned self] property in
            sceneGraphScene.background = property.materialProperty
        }
        lightingEnvironment.didChange = { [unowned self] _ in
            updateEnvironmentLight()
        }
        environmentLight.light = Light(LightDescriptor(kind: .ambient, intensity: 0))
        scene.rootNode.addChild(environmentLight)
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
    /// A USD stage's animation plays on the first node read, under the key `"animation"`.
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
    /// the top-level nodes, so each takes the root's transform; its animations become a player.
    private func adopt(_ loaded: Scene) {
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
        sceneGraphScene.background = loaded.background
        for case let runtime as USDSceneRuntime in loaded.systems {
            let duration = (runtime.endTimeCode - runtime.startTimeCode) / runtime.timeCodesPerSecond
            guard duration > 0, duration.isFinite, let first else { continue }
            runtime.loops = false
            let animation = SCNAnimation(duration: duration) { [runtime] time in
                runtime.time = time
                try? runtime.apply(at: runtime.timeCode)
            }
            let player = SCNAnimationPlayer(animation: animation)
            first.addAnimationPlayer(player, forKey: first.animationKeys.isEmpty ? "animation" : nil)
            // SceneKit plays what it reads.
            player.play()
        }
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

    private func updateEnvironmentLight() {
        let property = lightingEnvironment.materialProperty
        let color: SIMD4<Float>? = switch property.contents {
        case .none: nil
        case .color(let color): color
        case .scalar(let value): SIMD4(value, value, value, 1)
        case .texture(.image(let image)): Self.averageColor(image)
        case .texture: SIMD4(1, 1, 1, 1)
        }
        environmentLight.light?.color = (color ?? .zero).xyz
        environmentLight.light?.intensity = color == nil ? 0 : 1000 * property.intensity
    }

    /// An image's mean colour, linear.
    static func averageColor(_ image: ImageBuffer) -> SIMD4<Float> {
        let channels: (r: Int, g: Int, b: Int)? = switch image.format {
        case .rgba8, .rgb8: (0, 1, 2)
        case .bgra8: (2, 1, 0)
        case .argb8: (1, 2, 3)
        default: nil
        }
        guard let channels, image.width > 0, image.height > 0 else { return SIMD4(1, 1, 1, 1) }
        var sum = SIMD3<Float>.zero
        let bytes = image.format.bytesPerPixel
        for row in 0..<image.height {
            for column in 0..<image.width {
                let base = row * image.bytesPerRow + column * bytes
                sum += SIMD3(
                    linear(Float(image.pixels[base + channels.r]) / 255),
                    linear(Float(image.pixels[base + channels.g]) / 255),
                    linear(Float(image.pixels[base + channels.b]) / 255)
                )
            }
        }
        return SIMD4(sum / Float(image.width * image.height), 1)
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
    }
}

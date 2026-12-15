import Foundation
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

/// A place in a scene, as SceneKit's `SCNNode`, over a SceneGraph `Node`: a transform, what it shows, and children.
///
/// The node and its SceneGraph node stay in step: change the tree through this API, and the SceneGraph tree follows.
public final class SCNNode: NSObject, NSCopying {

    /// The node in swift-scene's terms.
    public let sceneGraphNode: Node

    private var childList: [SCNNode] = []

    public private(set) weak var parent: SCNNode?

    private var storedGeometry: SCNGeometry?

    private var storedLight: SCNLight?

    private var storedCamera: SCNCamera?

    /// Animation players by key, in the order they were added.
    private var players: [(key: String, player: SCNAnimationPlayer)] = []

    /// The SceneKit faces of the node's particle systems, so they come back as they were added.
    var particleSystemWrappers: [SCNParticleSystem] = []

    /// The actions run with a key, so `action(forKey:)` gives back the one run.
    var keyedActions: [String: SCNAction] = [:]

    /// The constraints as set; the SceneGraph node holds what they made.
    var storedConstraints: [SCNConstraint]?

    /// Properties a transaction is moving to values set inside it.
    var implicitAnimations: [SCNAnimatedProperty: SCNImplicitAnimation] = [:]

    /// What modules built on SceneSCN keep on the node, by a key of their own: SceneSCNPhysics's body, say.
    package var attachments: [String: AnyObject] = [:]

    public override convenience init() {
        self.init(wrapping: Node())
    }

    public convenience init(geometry: SCNGeometry?) {
        self.init()
        self.geometry = geometry
    }

    /// The SceneKit face of a SceneGraph node and the nodes below it, which it shares.
    public convenience init(wrapping node: Node) {
        var wrapper = Wrapper()
        self.init(wrapping: node, with: &wrapper)
    }

    init(wrapping node: Node, with wrapper: inout Wrapper) {
        sceneGraphNode = node
        storedGeometry = node.geometry.map { wrapper.geometry($0) }
        storedLight = node.light.map { wrapper.light($0) }
        storedCamera = node.camera.map { wrapper.camera($0) }
        super.init()
        for child in node.children {
            let wrapped = SCNNode(wrapping: child, with: &wrapper)
            wrapped.parent = self
            childList.append(wrapped)
        }
    }

    /// Wraps each SceneGraph geometry, material, light and camera once, so ones the tree shares stay shared.
    struct Wrapper {
        var geometries: [ObjectIdentifier: SCNGeometry] = [:]
        var materials: [ObjectIdentifier: SCNMaterial] = [:]
        var lights: [ObjectIdentifier: SCNLight] = [:]
        var cameras: [ObjectIdentifier: SCNCamera] = [:]

        mutating func geometry(_ geometry: Geometry) -> SCNGeometry {
            if let known = geometries[ObjectIdentifier(geometry)] { return known }
            let materials = geometry.materials.map { material in
                if let known = self.materials[ObjectIdentifier(material)] { return known }
                let wrapped = SCNMaterial(wrapping: material)
                self.materials[ObjectIdentifier(material)] = wrapped
                return wrapped
            }
            let wrapped = SCNGeometry(wrapping: geometry, materials: materials)
            geometries[ObjectIdentifier(geometry)] = wrapped
            return wrapped
        }

        mutating func light(_ light: Light) -> SCNLight {
            if let known = lights[ObjectIdentifier(light)] { return known }
            let wrapped = SCNLight(wrapping: light)
            lights[ObjectIdentifier(light)] = wrapped
            return wrapped
        }

        mutating func camera(_ camera: Camera) -> SCNCamera {
            if let known = cameras[ObjectIdentifier(camera)] { return known }
            let wrapped = SCNCamera(wrapping: camera)
            cameras[ObjectIdentifier(camera)] = wrapped
            return wrapped
        }
    }

    // MARK: Copying

    /// A copy of the node and the nodes below it, sharing their geometries, lights and cameras, as SceneKit's.
    public func clone() -> SCNNode {
        SCNNode(cloneOf: self, node: sceneGraphNode.clone())
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        clone()
    }

    private init(cloneOf original: SCNNode, node: Node) {
        sceneGraphNode = node
        storedGeometry = original.storedGeometry
        storedLight = original.storedLight
        storedCamera = original.storedCamera
        particleSystemWrappers = original.particleSystemWrappers
        super.init()
        // SceneGraph clones children in order; any the SceneKit tree doesn't know of are at the end.
        for (child, clonedNode) in zip(original.childList, node.children) {
            let wrapped = SCNNode(cloneOf: child, node: clonedNode)
            wrapped.parent = self
            childList.append(wrapped)
        }
    }

    // MARK: Contents

    public var name: String? {
        get { sceneGraphNode.name }
        set { sceneGraphNode.name = newValue }
    }

    public var geometry: SCNGeometry? {
        get { storedGeometry }
        set {
            storedGeometry = newValue
            sceneGraphNode.geometry = newValue?.sceneGraphGeometry
        }
    }

    public var light: SCNLight? {
        get { storedLight }
        set {
            storedLight = newValue
            sceneGraphNode.light = newValue?.sceneGraphLight
        }
    }

    public var camera: SCNCamera? {
        get { storedCamera }
        set {
            storedCamera = newValue
            sceneGraphNode.camera = newValue?.sceneGraphCamera
        }
    }

    // MARK: Transform

    // Inside an animating `SCNTransaction`, position, orientation, scale and opacity move to what is set over its
    // duration; they read back what was set at once, while the SceneGraph node holds where it has got to.

    /// The orientation set, which a transaction may still be moving the node to.
    private var modelOrientation: (rotation: Quaternion, eulerAngles: SIMD3<Float>?) {
        if case .orientation(let rotation, let euler)? = animatedTarget(.orientation) { return (rotation, euler) }
        return (sceneGraphNode.orientation, nil)
    }

    public var simdPosition: SIMD3<Float> {
        get {
            if case .position(let value)? = animatedTarget(.position) { return value }
            return sceneGraphNode.position
        }
        set { setAnimated(.position(newValue)) }
    }

    public var position: SCNVector3 {
        get { SCNVector3(simdPosition) }
        set { simdPosition = SIMD3(newValue) }
    }

    public var simdOrientation: simd_quatf {
        get { simdQuaternion(modelOrientation.rotation) }
        set { setAnimated(.orientation(coreQuaternion(newValue).normalized, eulerAngles: nil)) }
    }

    public var orientation: SCNQuaternion {
        get { SCNQuaternion(modelOrientation.rotation.vector) }
        set { setAnimated(.orientation(Quaternion(vector: SIMD4(newValue)).normalized, eulerAngles: nil)) }
    }

    /// The rotation as an axis (x, y, z) and an angle in radians (w).
    public var simdRotation: SIMD4<Float> {
        get {
            guard animatedTarget(.orientation) != nil else { return sceneGraphNode.rotation }
            let rotation = modelOrientation.rotation
            return SIMD4(rotation.axis, rotation.angle)
        }
        set { setAnimated(.orientation(Quaternion(angle: newValue.w, axis: newValue.xyz).normalized, eulerAngles: nil)) }
    }

    public var rotation: SCNVector4 {
        get { SCNVector4(simdRotation) }
        set { simdRotation = SIMD4(newValue) }
    }

    /// Pitch, yaw and roll, in radians, as SceneKit applies them: roll, then yaw, then pitch. They read back as set.
    public var simdEulerAngles: SIMD3<Float> {
        get {
            guard animatedTarget(.orientation) != nil else { return sceneGraphNode.eulerAngles }
            let model = modelOrientation
            return model.eulerAngles ?? model.rotation.eulerAngles(sceneKitReadBack: true)
        }
        set { setAnimated(.orientation(Quaternion(eulerAngles: newValue).normalized, eulerAngles: newValue)) }
    }

    public var eulerAngles: SCNVector3 {
        get { SCNVector3(simdEulerAngles) }
        set { simdEulerAngles = SIMD3(newValue) }
    }

    public var simdScale: SIMD3<Float> {
        get {
            if case .scale(let value)? = animatedTarget(.scale) { return value }
            return sceneGraphNode.scale
        }
        set { setAnimated(.scale(newValue)) }
    }

    public var scale: SCNVector3 {
        get { SCNVector3(simdScale) }
        set { simdScale = SIMD3(newValue) }
    }

    public var simdPivot: simd_float4x4 {
        get { simdMatrix(sceneGraphNode.pivot) }
        set { sceneGraphNode.pivot = coreMatrix(newValue) }
    }

    public var pivot: SCNMatrix4 {
        get { SCNMatrix4(sceneGraphNode.pivot) }
        set { sceneGraphNode.pivot = Matrix4x4(newValue) }
    }

    /// The transform within the parent. Setting it takes it apart into position, rotation and scale, at once: a
    /// transform set as a matrix doesn't animate in a transaction.
    public var simdTransform: simd_float4x4 {
        get { simdMatrix(sceneGraphNode.transform) }
        set { setTransform(coreMatrix(newValue)) }
    }

    public var transform: SCNMatrix4 {
        get { SCNMatrix4(sceneGraphNode.transform) }
        set { setTransform(Matrix4x4(newValue)) }
    }

    private func setTransform(_ matrix: Matrix4x4) {
        cancelImplicitAnimations([.position, .orientation, .scale])
        sceneGraphNode.transform = matrix
    }

    public var simdWorldTransform: simd_float4x4 {
        get { simdMatrix(sceneGraphNode.worldTransform) }
        set {
            let parentWorld = parent?.sceneGraphNode.worldTransform ?? .identity
            setTransform((parentWorld.inverse ?? .identity) * coreMatrix(newValue))
        }
    }

    public var worldTransform: SCNMatrix4 {
        SCNMatrix4(sceneGraphNode.worldTransform)
    }

    public var simdWorldPosition: SIMD3<Float> {
        get { sceneGraphNode.worldPosition }
        set {
            let parentWorld = parent?.sceneGraphNode.worldTransform ?? .identity
            simdPosition = (parentWorld.inverse ?? .identity).transformPoint(newValue)
        }
    }

    public var worldPosition: SCNVector3 {
        get { SCNVector3(simdWorldPosition) }
        set { simdWorldPosition = SIMD3(newValue) }
    }

    public var simdWorldOrientation: simd_quatf {
        get { simdQuaternion(Self.rotation(of: sceneGraphNode.worldTransform)) }
        set {
            let parentRotation = parent.map { Self.rotation(of: $0.sceneGraphNode.worldTransform) } ?? .identity
            setAnimated(.orientation((parentRotation.inverse * coreQuaternion(newValue)).normalized, eulerAngles: nil))
        }
    }

    public var worldOrientation: SCNQuaternion {
        get { SCNQuaternion(coreQuaternion(simdWorldOrientation).vector) }
        set { simdWorldOrientation = simdQuaternion(Quaternion(vector: SIMD4(newValue))) }
    }

    /// The rotation in a transform, whatever its scale.
    static func rotation(of matrix: Matrix4x4) -> Quaternion {
        let (c0, c1, c2, _) = matrix.columns
        func unit(_ c: SIMD4<Float>) -> SIMD4<Float> {
            let length = c.xyz.length
            return length > 0 ? SIMD4(c.xyz / length, 0) : c
        }
        return Quaternion(rotationMatrix: Matrix4x4(unit(c0), unit(c1), unit(c2), SIMD4(0, 0, 0, 1)))
    }

    /// The way a node faces when it isn't turned: -z.
    public static var simdLocalFront: SIMD3<Float> { SIMD3(0, 0, -1) }

    public static var simdLocalUp: SIMD3<Float> { SIMD3(0, 1, 0) }

    public static var simdLocalRight: SIMD3<Float> { SIMD3(1, 0, 0) }

    public static var localFront: SCNVector3 { SCNVector3(simdLocalFront) }

    public static var localUp: SCNVector3 { SCNVector3(simdLocalUp) }

    public static var localRight: SCNVector3 { SCNVector3(simdLocalRight) }

    public var simdWorldFront: SIMD3<Float> {
        Self.rotation(of: sceneGraphNode.worldTransform).act(Self.simdLocalFront)
    }

    public var simdWorldUp: SIMD3<Float> {
        Self.rotation(of: sceneGraphNode.worldTransform).act(Self.simdLocalUp)
    }

    public var simdWorldRight: SIMD3<Float> {
        Self.rotation(of: sceneGraphNode.worldTransform).act(Self.simdLocalRight)
    }

    /// Turns the node so `localFront` points at `worldTarget`, with its up toward `worldUp`; both in the scene's space.
    public func simdLook(at worldTarget: SIMD3<Float>, up worldUp: SIMD3<Float>, localFront: SIMD3<Float>) {
        let eye = simdWorldPosition
        guard (worldTarget - eye).length > 0 else { return }
        // The rotation that turns -z to the target, then the one that turns `localFront` to -z first.
        guard let facing = Matrix4x4.lookAt(eye: eye, target: worldTarget, up: worldUp).inverse else { return }
        let toFront = Quaternion(from: localFront.normalized, to: Self.simdLocalFront)
        let world = Quaternion(rotationMatrix: facing) * toFront
        let parentRotation = parent.map { Self.rotation(of: $0.sceneGraphNode.worldTransform) } ?? .identity
        setAnimated(.orientation((parentRotation.inverse * world).normalized, eulerAngles: nil))
    }

    /// Turns the node's -z toward `worldTarget`, keeping the world's y up.
    public func simdLook(at worldTarget: SIMD3<Float>) {
        simdLook(at: worldTarget, up: Self.simdLocalUp, localFront: Self.simdLocalFront)
    }

    public func look(at worldTarget: SCNVector3) {
        simdLook(at: SIMD3(worldTarget))
    }

    public func look(at worldTarget: SCNVector3, up worldUp: SCNVector3, localFront: SCNVector3) {
        simdLook(at: SIMD3(worldTarget), up: SIMD3(worldUp), localFront: SIMD3(localFront))
    }

    /// Moves the node along its own axes.
    public func simdLocalTranslate(by translation: SIMD3<Float>) {
        simdPosition += sceneGraphNode.orientation.act(translation)
    }

    public func localTranslate(by translation: SCNVector3) {
        simdLocalTranslate(by: SIMD3(translation))
    }

    /// Turns the node by `rotation`, in its own space.
    public func simdLocalRotate(by rotation: simd_quatf) {
        setAnimated(.orientation((modelOrientation.rotation * coreQuaternion(rotation)).normalized, eulerAngles: nil))
    }

    public func simdConvertPosition(_ position: SIMD3<Float>, to node: SCNNode?) -> SIMD3<Float> {
        sceneGraphNode.convertPosition(position, to: node?.sceneGraphNode)
    }

    public func simdConvertPosition(_ position: SIMD3<Float>, from node: SCNNode?) -> SIMD3<Float> {
        sceneGraphNode.convertPosition(position, from: node?.sceneGraphNode)
    }

    public func convertPosition(_ position: SCNVector3, to node: SCNNode?) -> SCNVector3 {
        SCNVector3(simdConvertPosition(SIMD3(position), to: node))
    }

    public func convertPosition(_ position: SCNVector3, from node: SCNNode?) -> SCNVector3 {
        SCNVector3(simdConvertPosition(SIMD3(position), from: node))
    }

    /// A direction in this node's space, in another node's, or the scene's for nil.
    public func simdConvertVector(_ vector: SIMD3<Float>, to node: SCNNode?) -> SIMD3<Float> {
        let inScene = sceneGraphNode.worldTransform.transformDirection(vector)
        guard let node else { return inScene }
        return (node.sceneGraphNode.worldTransform.inverse ?? .identity).transformDirection(inScene)
    }

    public func simdConvertVector(_ vector: SIMD3<Float>, from node: SCNNode?) -> SIMD3<Float> {
        let inScene = node.map { $0.sceneGraphNode.worldTransform.transformDirection(vector) } ?? vector
        return (sceneGraphNode.worldTransform.inverse ?? .identity).transformDirection(inScene)
    }

    // MARK: Appearance

    public var isHidden: Bool {
        get { sceneGraphNode.isHidden }
        set { sceneGraphNode.isHidden = newValue }
    }

    public var opacity: CGFloat {
        get {
            if case .opacity(let value)? = animatedTarget(.opacity) { return CGFloat(value) }
            return CGFloat(sceneGraphNode.opacity)
        }
        set { setAnimated(.opacity(Float(newValue))) }
    }

    /// When the node's geometry is drawn among the rest: lower first.
    public var renderingOrder: Int {
        get { sceneGraphNode.renderingOrder }
        set { sceneGraphNode.renderingOrder = newValue }
    }

    public var categoryBitMask: Int {
        get { sceneGraphNode.categoryBitMask }
        set { sceneGraphNode.categoryBitMask = newValue }
    }

    /// Whether the node's own geometry, not its children's, casts shadows.
    public var castsShadow: Bool {
        get { sceneGraphNode.castsShadow }
        set { sceneGraphNode.castsShadow = newValue }
    }

    /// A paused node's animations and actions, and those below it, wait.
    public var isPaused: Bool {
        get { sceneGraphNode.isPaused }
        set { sceneGraphNode.isPaused = newValue }
    }

    // MARK: Tree

    public var childNodes: [SCNNode] { childList }

    /// Adds a child last; a node in another parent moves. Adding the node or one of its ancestors does nothing.
    public func addChildNode(_ child: SCNNode) {
        insertChildNode(child, at: child.parent === self ? childList.count - 1 : childList.count)
    }

    public func insertChildNode(_ child: SCNNode, at index: Int) {
        guard child !== self, !isDescendant(of: child) else { return }
        child.removeFromParentNode()
        let index = min(max(index, 0), childList.count)
        // The SceneKit children come first in the SceneGraph node, in the same order.
        sceneGraphNode.insertChild(child.sceneGraphNode, at: index)
        childList.insert(child, at: index)
        child.parent = self
    }

    public func removeFromParentNode() {
        guard let parent else { return }
        parent.childList.removeAll { $0 === self }
        self.parent = nil
        sceneGraphNode.removeFromParent()
    }

    public func replaceChildNode(_ oldChild: SCNNode, with newChild: SCNNode) {
        guard let index = childList.firstIndex(where: { $0 === oldChild }) else { return }
        oldChild.removeFromParentNode()
        insertChildNode(newChild, at: index)
    }

    private func isDescendant(of ancestor: SCNNode) -> Bool {
        var node = parent
        while let current = node {
            if current === ancestor { return true }
            node = current.parent
        }
        return false
    }

    public func childNode(withName name: String, recursively: Bool) -> SCNNode? {
        for child in childList {
            if child.name == name { return child }
            if recursively, let found = child.childNode(withName: name, recursively: true) { return found }
        }
        return nil
    }

    public func childNodes(passingTest predicate: (SCNNode, UnsafeMutablePointer<ObjCBool>) -> Bool) -> [SCNNode] {
        var found: [SCNNode] = []
        enumerateChildNodes { node, stop in
            if predicate(node, stop) { found.append(node) }
        }
        return found
    }

    /// Every node below this one, depth first.
    public func enumerateChildNodes(_ block: (SCNNode, UnsafeMutablePointer<ObjCBool>) -> Void) {
        var stop = ObjCBool(false)
        withUnsafeMutablePointer(to: &stop) { pointer in
            for child in childList {
                guard child.enumerate(block, stop: pointer) else { return }
            }
        }
    }

    /// This node and every node below it, depth first.
    public func enumerateHierarchy(_ block: (SCNNode, UnsafeMutablePointer<ObjCBool>) -> Void) {
        var stop = ObjCBool(false)
        withUnsafeMutablePointer(to: &stop) { pointer in
            _ = enumerate(block, stop: pointer)
        }
    }

    /// False once the block stops it.
    private func enumerate(_ block: (SCNNode, UnsafeMutablePointer<ObjCBool>) -> Void, stop: UnsafeMutablePointer<ObjCBool>) -> Bool {
        block(self, stop)
        if stop.pointee.boolValue { return false }
        for child in childList {
            guard child.enumerate(block, stop: stop) else { return false }
        }
        return true
    }

    // MARK: Bounds

    /// The bounds of the node's geometry and every geometry below it, in the node's space.
    public var boundingBox: (min: SCNVector3, max: SCNVector3) {
        get {
            let box = sceneGraphNode.hierarchyBoundingBox
            return box.isEmpty ? (SCNVector3Zero, SCNVector3Zero) : (SCNVector3(box.min), SCNVector3(box.max))
        }
    }

    public var boundingSphere: (center: SCNVector3, radius: Float) {
        let box = sceneGraphNode.hierarchyBoundingBox
        guard !box.isEmpty else { return (SCNVector3Zero, 0) }
        let sphere = box.boundingSphere
        return (SCNVector3(sphere.center), sphere.radius)
    }

    // MARK: Animations

    /// The keys of the animations on the node, in the order they were added.
    public var animationKeys: [String] {
        players.map(\.key)
    }

    public func animationPlayer(forKey key: String) -> SCNAnimationPlayer? {
        players.first { $0.key == key }?.player
    }

    /// Adds a player under `key`, or a key of its own for nil, replacing any with the same key.
    public func addAnimationPlayer(_ player: SCNAnimationPlayer, forKey key: String?) {
        let key = key ?? "animation-\(players.count)"
        players.removeAll { $0.key == key }
        players.append((key, player))
    }

    public func removeAnimation(forKey key: String) {
        players.removeAll { $0.key == key }
    }

    public func removeAllAnimations() {
        players.removeAll()
    }

    /// Moves the node's animations, and those below it, on by `seconds`.
    func advanceAnimations(by seconds: Double) {
        guard !isPaused else { return }
        for (_, player) in players {
            player.advance(by: seconds)
        }
        advanceImplicitAnimations(by: seconds)
        for child in childList {
            child.advanceAnimations(by: seconds)
        }
    }

    public override var description: String {
        "SCNNode(\(name ?? "unnamed"), \(childList.count) children)"
    }
}

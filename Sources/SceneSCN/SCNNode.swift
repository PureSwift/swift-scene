import Foundation
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

/// What SceneKit may take for granted about how a node moves, as SceneKit's.
public enum SCNMovabilityHint: Int, Sendable {
    case fixed = 0
    case movable = 1
}

/// What a node is to the focus system, as SceneKit's.
public enum SCNNodeFocusBehavior: Int, Sendable {
    case none = 0
    case occluding = 1
    case focusable = 2
}

/// A place in a scene, as SceneKit's `SCNNode`, over a SceneGraph `Node`: a transform, what it shows, and children.
///
/// The node and its SceneGraph node stay in step: change the tree through this API, and the SceneGraph tree follows.
public final class SCNNode: NSObject, NSCopying {

    /// The node in swift-scene's terms.
    public let sceneGraphNode: Node

    private var childList: [SCNNode] = []

    private weak var storedParent: SCNNode?

    /// The node a presentation node shows; nil for any other node.
    private weak var presented: SCNNode?

    /// Whether the node shows where another is drawn. Changing one does nothing.
    let isPresentation: Bool

    private var storedPresentation: SCNNode?

    private var storedGeometry: SCNGeometry?

    private var storedSkinner: SCNSkinner?

    private var storedMorpher: SCNMorpher?

    /// The geometry drawn in place of the node's own while it has a skinner or a morpher.
    private var deformedGeometry: SCNDeformedGeometry?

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
    package var attachments: [String: AnyObject] {
        get { source.storedAttachments }
        set { if !isPresentation { storedAttachments = newValue } }
    }

    private var storedAttachments: [String: AnyObject] = [:]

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
        isPresentation = false
        storedGeometry = node.geometry.map { wrapper.geometry($0) }
        storedLight = node.light.map { wrapper.light($0) }
        storedCamera = node.camera.map { wrapper.camera($0) }
        super.init()
        for child in node.children {
            let wrapped = SCNNode(wrapping: child, with: &wrapper)
            wrapped.storedParent = self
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

    /// A copy of the node and the nodes below it, sharing their geometries, lights and cameras, as SceneKit's. Skinners
    /// and morphers are copied: the copies' skinners follow the same bones, and their morphers have weights of their own.
    public func clone() -> SCNNode {
        SCNNode(cloneOf: self, node: sceneGraphNode.clone())
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        clone()
    }

    private init(cloneOf original: SCNNode, node: Node) {
        let original = original.source
        sceneGraphNode = node
        isPresentation = false
        storedGeometry = original.storedGeometry
        storedLight = original.storedLight
        storedCamera = original.storedCamera
        storedSkinner = original.storedSkinner?.duplicate()
        storedMorpher = original.storedMorpher?.duplicate()
        movabilityHint = original.movabilityHint
        focusBehavior = original.focusBehavior
        particleSystemWrappers = original.particleSystemWrappers
        super.init()
        if original.deformedGeometry != nil { updateDeformedGeometry() }
        // SceneGraph clones children in order; any the SceneKit tree doesn't know of are at the end.
        for (child, clonedNode) in zip(original.childList, node.children) {
            let wrapped = SCNNode(cloneOf: child, node: clonedNode)
            wrapped.storedParent = self
            childList.append(wrapped)
        }
    }

    // MARK: Presentation

    private init(presenting node: SCNNode) {
        sceneGraphNode = node.sceneGraphNode
        isPresentation = true
        presented = node
        super.init()
    }

    /// The node as it's drawn now, with its animations applied: where a transaction has moved it so far, say, when the
    /// node itself already reads as it will end up. Its parent and children are theirs, and its `boundingBox` is that of
    /// skinned and morphed meshes as posed. Changing it does nothing.
    public var presentation: SCNNode {
        if isPresentation { return self }
        if let storedPresentation { return storedPresentation }
        let made = SCNNode(presenting: self)
        storedPresentation = made
        return made
    }

    /// The node that keeps what this one shows: itself, but for a presentation node.
    private var source: SCNNode { presented ?? self }

    public var parent: SCNNode? {
        isPresentation ? presented?.storedParent?.presentation : storedParent
    }

    // MARK: Contents

    public var name: String? {
        get { sceneGraphNode.name }
        set { if !isPresentation { sceneGraphNode.name = newValue } }
    }

    /// Setting it gives the node's skinner a new base geometry too, as in SceneKit.
    public var geometry: SCNGeometry? {
        get { source.storedGeometry }
        set {
            guard !isPresentation else { return }
            storedGeometry = newValue
            if let newValue { storedSkinner?.baseGeometry = newValue }
            updateDeformedGeometry()
        }
    }

    /// Moves the geometry's vertices with bones. The mesh is then where its bones put it, whatever the node's own
    /// transform. A node given a skinner gives it its geometry as base geometry, if it has one.
    public var skinner: SCNSkinner? {
        get { source.storedSkinner }
        set {
            guard !isPresentation else { return }
            storedSkinner = newValue
            if let storedGeometry { newValue?.baseGeometry = storedGeometry }
            updateDeformedGeometry()
        }
    }

    /// Blends the geometry with others, before any skinner moves it. A presentation node's has the weights drawn now.
    public var morpher: SCNMorpher? {
        get { isPresentation ? presented?.storedMorpher?.presented() : storedMorpher }
        set {
            guard !isPresentation else { return }
            storedMorpher = newValue
            updateDeformedGeometry()
        }
    }

    /// Gives the SceneGraph node the geometry to draw: the node's own, or its deformed one.
    private func updateDeformedGeometry() {
        guard storedGeometry != nil, storedSkinner != nil || storedMorpher != nil else {
            deformedGeometry = nil
            sceneGraphNode.geometry = storedGeometry?.sceneGraphGeometry
            return
        }
        let deformed = SCNDeformedGeometry()
        deformedGeometry = deformed
        sceneGraphNode.geometry = deformed.geometry
        poseGeometry()
    }

    /// Deforms the node's geometry by its morpher's weights and its skinner's bones as they are drawn now.
    private func poseGeometry() {
        guard let deformedGeometry, let storedGeometry else { return }
        deformedGeometry.pose(storedGeometry, morpher: storedMorpher, skinner: storedSkinner,
                              world: sceneGraphNode.worldTransform)
    }

    /// Deforms the geometries of the node and those below it that have a skinner or a morpher, for what is about to
    /// draw, hit or measure them.
    func poseGeometries() {
        let node = source
        node.poseGeometry()
        for child in node.childList {
            child.poseGeometries()
        }
    }

    public var light: SCNLight? {
        get { source.storedLight }
        set {
            guard !isPresentation else { return }
            storedLight = newValue
            sceneGraphNode.light = newValue?.sceneGraphLight
        }
    }

    public var camera: SCNCamera? {
        get { source.storedCamera }
        set {
            guard !isPresentation else { return }
            storedCamera = newValue
            sceneGraphNode.camera = newValue?.sceneGraphCamera
        }
    }

    /// Kept, not used: swift-scene draws no motion blur.
    public var movabilityHint = SCNMovabilityHint.fixed

    /// Kept, not used.
    public var focusBehavior = SCNNodeFocusBehavior.none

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
        get { modelOrientation.rotation }
        set { setAnimated(.orientation(newValue.normalized, eulerAngles: nil)) }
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
            return SIMD4(rotation.turnAxis, rotation.angle)
        }
        set { setAnimated(.orientation(Quaternion(angle: newValue.w, around: newValue.xyz).normalized, eulerAngles: nil)) }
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
        get { sceneGraphNode.pivot }
        set { if !isPresentation { sceneGraphNode.pivot = newValue } }
    }

    public var pivot: SCNMatrix4 {
        get { SCNMatrix4(sceneGraphNode.pivot) }
        set { simdPivot = Matrix4x4(newValue) }
    }

    /// The transform within the parent. Setting it takes it apart into position, rotation and scale, at once: a
    /// transform set as a matrix doesn't animate in a transaction.
    public var simdTransform: simd_float4x4 {
        get { localMatrix }
        set { setTransform(newValue) }
    }

    public var transform: SCNMatrix4 {
        get { SCNMatrix4(localMatrix) }
        set { setTransform(Matrix4x4(newValue)) }
    }

    /// The transform within the parent as set, where a transaction may still be moving the node to.
    var localTransform: LocalTransform {
        var local = sceneGraphNode.localTransform
        if !implicitAnimations.isEmpty {
            local.transform = Transform(scale: simdScale, rotation: modelOrientation.rotation, translation: simdPosition)
        }
        return local
    }

    private var localMatrix: Matrix4x4 { localTransform.matrix }

    /// The transform in the scene, with the node and those above it where they were set.
    private var worldMatrix: Matrix4x4 {
        var current: SCNNode? = isPresentation ? nil : self
        var isMoving = false
        while let node = current, !isMoving {
            isMoving = !node.implicitAnimations.isEmpty
            current = node.storedParent
        }
        guard isMoving else { return sceneGraphNode.worldTransform }
        return (storedParent?.worldMatrix ?? .identity) * localMatrix
    }

    private func setTransform(_ matrix: Matrix4x4) {
        guard !isPresentation else { return }
        cancelImplicitAnimations([.position, .orientation, .scale])
        sceneGraphNode.transform = matrix
    }

    public var simdWorldTransform: simd_float4x4 {
        get { worldMatrix }
        set {
            let parentWorld = parent?.worldMatrix ?? .identity
            setTransform((parentWorld.inverted ?? .identity) * newValue)
        }
    }

    public var worldTransform: SCNMatrix4 {
        SCNMatrix4(worldMatrix)
    }

    public func setWorldTransform(_ worldTransform: SCNMatrix4) {
        simdWorldTransform = Matrix4x4(worldTransform)
    }

    public var simdWorldPosition: SIMD3<Float> {
        get { worldMatrix.translation }
        set {
            let parentWorld = parent?.worldMatrix ?? .identity
            simdPosition = (parentWorld.inverted ?? .identity).transformPoint(newValue)
        }
    }

    public var worldPosition: SCNVector3 {
        get { SCNVector3(simdWorldPosition) }
        set { simdWorldPosition = SIMD3(newValue) }
    }

    public var simdWorldOrientation: simd_quatf {
        get { Self.rotation(of: worldMatrix) }
        set {
            let parentRotation = parent.map { Self.rotation(of: $0.worldMatrix) } ?? .identity
            setAnimated(.orientation((parentRotation.inverse * newValue).normalized, eulerAngles: nil))
        }
    }

    public var worldOrientation: SCNQuaternion {
        get { SCNQuaternion(simdWorldOrientation.vector) }
        set { simdWorldOrientation = Quaternion(vector: SIMD4(newValue)) }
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
        Self.rotation(of: worldMatrix).act(Self.simdLocalFront)
    }

    public var simdWorldUp: SIMD3<Float> {
        Self.rotation(of: worldMatrix).act(Self.simdLocalUp)
    }

    public var simdWorldRight: SIMD3<Float> {
        Self.rotation(of: worldMatrix).act(Self.simdLocalRight)
    }

    public var worldFront: SCNVector3 { SCNVector3(simdWorldFront) }

    public var worldUp: SCNVector3 { SCNVector3(simdWorldUp) }

    public var worldRight: SCNVector3 { SCNVector3(simdWorldRight) }

    /// Turns the node so `localFront` points at `worldTarget`, with its up toward `worldUp`; both in the scene's space.
    public func simdLook(at worldTarget: SIMD3<Float>, up worldUp: SIMD3<Float>, localFront: SIMD3<Float>) {
        let eye = simdWorldPosition
        guard (worldTarget - eye).length > 0 else { return }
        // The rotation that turns -z to the target, then the one that turns `localFront` to -z first.
        guard let facing = Matrix4x4.lookAt(eye: eye, target: worldTarget, up: worldUp).inverted else { return }
        let toFront = Quaternion(turning: localFront.normalized, to: Self.simdLocalFront)
        let world = Quaternion(rotationMatrix: facing) * toFront
        let parentRotation = parent.map { Self.rotation(of: $0.worldMatrix) } ?? .identity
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
        simdPosition += modelOrientation.rotation.act(translation)
    }

    public func localTranslate(by translation: SCNVector3) {
        simdLocalTranslate(by: SIMD3(translation))
    }

    /// Turns the node by `rotation`, in its own space.
    public func simdLocalRotate(by rotation: simd_quatf) {
        setAnimated(.orientation((modelOrientation.rotation * rotation).normalized, eulerAngles: nil))
    }

    public func localRotate(by rotation: SCNQuaternion) {
        simdLocalRotate(by: Quaternion(vector: SIMD4(rotation)))
    }

    /// Turns the node about a point, both in the scene's space, carrying it around the point.
    public func simdRotate(by worldRotation: simd_quatf, aroundTarget worldTarget: SIMD3<Float>) {
        let turn = Matrix4x4(translation: worldTarget) * Matrix4x4(rotation: worldRotation.normalized)
            * Matrix4x4(translation: -worldTarget)
        simdWorldTransform = turn * worldMatrix
    }

    public func rotate(by worldRotation: SCNQuaternion, aroundTarget worldTarget: SCNVector3) {
        simdRotate(by: Quaternion(vector: SIMD4(worldRotation)), aroundTarget: SIMD3(worldTarget))
    }

    // MARK: Converting

    /// From this node's space to another's, or the scene's for nil.
    private func matrix(to node: SCNNode?) -> Matrix4x4 {
        guard let node else { return worldMatrix }
        return (node.worldMatrix.inverted ?? .identity) * worldMatrix
    }

    /// To this node's space from another's, or the scene's for nil.
    private func matrix(from node: SCNNode?) -> Matrix4x4 {
        (worldMatrix.inverted ?? .identity) * (node?.worldMatrix ?? .identity)
    }

    /// A point in this node's space, in another node's, or the scene's for nil.
    public func simdConvertPosition(_ position: SIMD3<Float>, to node: SCNNode?) -> SIMD3<Float> {
        matrix(to: node).transformPoint(position)
    }

    /// A point in another node's space, or the scene's for nil, in this node's.
    public func simdConvertPosition(_ position: SIMD3<Float>, from node: SCNNode?) -> SIMD3<Float> {
        matrix(from: node).transformPoint(position)
    }

    public func convertPosition(_ position: SCNVector3, to node: SCNNode?) -> SCNVector3 {
        SCNVector3(simdConvertPosition(SIMD3(position), to: node))
    }

    public func convertPosition(_ position: SCNVector3, from node: SCNNode?) -> SCNVector3 {
        SCNVector3(simdConvertPosition(SIMD3(position), from: node))
    }

    /// A direction in this node's space, in another node's, or the scene's for nil.
    public func simdConvertVector(_ vector: SIMD3<Float>, to node: SCNNode?) -> SIMD3<Float> {
        matrix(to: node).transformDirection(vector)
    }

    public func simdConvertVector(_ vector: SIMD3<Float>, from node: SCNNode?) -> SIMD3<Float> {
        matrix(from: node).transformDirection(vector)
    }

    public func convertVector(_ vector: SCNVector3, to node: SCNNode?) -> SCNVector3 {
        SCNVector3(simdConvertVector(SIMD3(vector), to: node))
    }

    public func convertVector(_ vector: SCNVector3, from node: SCNNode?) -> SCNVector3 {
        SCNVector3(simdConvertVector(SIMD3(vector), from: node))
    }

    /// A transform in this node's space, in another node's, or the scene's for nil.
    public func simdConvertTransform(_ transform: simd_float4x4, to node: SCNNode?) -> simd_float4x4 {
        matrix(to: node) * transform
    }

    public func simdConvertTransform(_ transform: simd_float4x4, from node: SCNNode?) -> simd_float4x4 {
        matrix(from: node) * transform
    }

    public func convertTransform(_ transform: SCNMatrix4, to node: SCNNode?) -> SCNMatrix4 {
        SCNMatrix4(simdConvertTransform(Matrix4x4(transform), to: node))
    }

    public func convertTransform(_ transform: SCNMatrix4, from node: SCNNode?) -> SCNMatrix4 {
        SCNMatrix4(simdConvertTransform(Matrix4x4(transform), from: node))
    }

    // MARK: Appearance

    public var isHidden: Bool {
        get { sceneGraphNode.isHidden }
        set { if !isPresentation { sceneGraphNode.isHidden = newValue } }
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
        set { if !isPresentation { sceneGraphNode.renderingOrder = newValue } }
    }

    public var categoryBitMask: Int {
        get { sceneGraphNode.categoryBitMask }
        set { if !isPresentation { sceneGraphNode.categoryBitMask = newValue } }
    }

    /// Whether the node's own geometry, not its children's, casts shadows.
    public var castsShadow: Bool {
        get { sceneGraphNode.castsShadow }
        set { if !isPresentation { sceneGraphNode.castsShadow = newValue } }
    }

    /// A paused node's animations and actions, and those below it, wait.
    public var isPaused: Bool {
        get { sceneGraphNode.isPaused }
        set { if !isPresentation { sceneGraphNode.isPaused = newValue } }
    }

    // MARK: Tree

    public var childNodes: [SCNNode] {
        isPresentation ? source.childList.map(\.presentation) : childList
    }

    /// Adds a child last; a node in another parent moves. Adding the node or one of its ancestors does nothing.
    public func addChildNode(_ child: SCNNode) {
        insertChildNode(child, at: child.storedParent === self ? childList.count - 1 : childList.count)
    }

    public func insertChildNode(_ child: SCNNode, at index: Int) {
        guard !isPresentation, !child.isPresentation, child !== self, !isDescendant(of: child) else { return }
        child.removeFromParentNode()
        let index = min(max(index, 0), childList.count)
        // The SceneKit children come first in the SceneGraph node, in the same order.
        sceneGraphNode.insertChild(child.sceneGraphNode, at: index)
        childList.insert(child, at: index)
        child.storedParent = self
    }

    public func removeFromParentNode() {
        guard let parent = storedParent else { return }
        parent.childList.removeAll { $0 === self }
        storedParent = nil
        sceneGraphNode.removeFromParent()
    }

    public func replaceChildNode(_ oldChild: SCNNode, with newChild: SCNNode) {
        guard let index = childList.firstIndex(where: { $0 === oldChild }) else { return }
        oldChild.removeFromParentNode()
        insertChildNode(newChild, at: index)
    }

    private func isDescendant(of ancestor: SCNNode) -> Bool {
        var node = storedParent
        while let current = node {
            if current === ancestor { return true }
            node = current.storedParent
        }
        return false
    }

    public func childNode(withName name: String, recursively: Bool) -> SCNNode? {
        for child in childNodes {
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
            for child in childNodes {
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
        for child in childNodes {
            guard child.enumerate(block, stop: stop) else { return false }
        }
        return true
    }

    // MARK: Bounds

    /// The bounds of the node's geometry and every geometry below it, in the node's space. Skinned and morphed meshes
    /// count as they are at rest, but for a presentation node, whose count as they're drawn.
    public var boundingBox: (min: SCNVector3, max: SCNVector3) {
        get {
            let box = bounds
            return box.isEmpty ? (SCNVector3Zero, SCNVector3Zero) : (SCNVector3(box.min), SCNVector3(box.max))
        }
    }

    public var boundingSphere: (center: SCNVector3, radius: Float) {
        let box = bounds
        guard !box.isEmpty else { return (SCNVector3Zero, 0) }
        let sphere = box.boundingSphere
        return (SCNVector3(sphere.center), sphere.radius)
    }

    private var bounds: BoundingBox {
        if isPresentation {
            poseGeometries()
            return sceneGraphNode.hierarchyBoundingBox
        }
        var box = storedGeometry?.sceneGraphGeometry.boundingBox ?? .empty
        for child in childList {
            box.formUnion(child.bounds.transformed(by: child.localMatrix))
        }
        return box
    }

    // MARK: Animations

    /// The keys of the animations on the node, in the order they were added.
    public var animationKeys: [String] {
        source.players.map(\.key)
    }

    public func animationPlayer(forKey key: String) -> SCNAnimationPlayer? {
        source.players.first { $0.key == key }?.player
    }

    /// Adds a player under `key`, or a key of its own for nil, replacing any with the same key.
    public func addAnimationPlayer(_ player: SCNAnimationPlayer, forKey key: String?) {
        guard !isPresentation else { return }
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
        var morphers: Set<ObjectIdentifier> = []
        advanceAnimations(by: seconds, advanced: &morphers)
    }

    /// Nodes may share a morpher, which moves on once: `morphers` has those that have.
    private func advanceAnimations(by seconds: Double, advanced morphers: inout Set<ObjectIdentifier>) {
        guard !isPaused else { return }
        for (_, player) in players {
            player.advance(by: seconds)
        }
        advanceImplicitAnimations(by: seconds)
        if let storedMorpher, morphers.insert(ObjectIdentifier(storedMorpher)).inserted {
            storedMorpher.advance(by: seconds)
        }
        for child in childList {
            child.advanceAnimations(by: seconds, advanced: &morphers)
        }
    }

    public override var description: String {
        "SCNNode(\(name ?? "unnamed"), \(childNodes.count) children)"
    }
}

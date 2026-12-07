//
//  NodeLink.swift
//  SceneGraph
//

#if hasFeature(Embedded)
/// Whether a node is still alive. Embedded Swift has no weak references, so each node keeps one
/// of these and marks it when it's freed; a ``NodeLink`` checks it before handing the node back.
@export(interface)
final class NodeLifetime {

    var isAlive = true
}

/// A reference to a node that doesn't keep it alive and turns to `nil` once the node is freed,
/// as a `weak` one does where Swift has them.
struct NodeLink<Value: Node> {

    private unowned(unsafe) var target: Value?

    private var lifetime: NodeLifetime?

    init(_ node: Value? = nil) {
        target = node
        lifetime = node?.lifetime
    }

    var node: Value? {
        lifetime?.isAlive == true ? target : nil
    }
}
#endif

//
//  DynamicTree.swift
//  Physics3D
//
//  Box3D's dynamic_tree.h and dynamic_tree.c: the bounding volume tree of
//  the broad-phase and of mesh and compound queries.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The tree keeps C's memory: its node, parent and proxy arrays and the
//  rebuild's scratch arrays are allocated, grown and freed with Core's
//  `b3Alloc`, `b3GrowAllocZeroed` and `b3Free`, as Box3D does, so node
//  indices, free lists and proxy ids are C's. A traversal stack is C's
//  `int stack[B3_TREE_STACK_SIZE]`, a temporary allocation. The median split
//  heuristic is Box3D's build setting (`B3_TREE_HEURISTIC 0`); the SAH
//  partition isn't compiled in Box3D and isn't ported.
//
//  The callbacks are non-escaping Swift closures without `void* context`.
//  The atomics of the relaxed queries and of `b3DynamicTree_MarkProxyMoved`
//  are Platform.swift's, plain loads and stores here.
//
//  Not ported: `b3DynamicTree_Save` and `b3DynamicTree_Load`, which write
//  and read a file with `fopen`.
//

// MARK: dynamic_tree.h

let B3_TREE_STACK_SIZE: Int32 = 512

// Used to mark a node as being moved such that pairs need to be generated and the tree
// may need to be rebuilt. This mark comes from a few sources:
// - updating the transform and AABB in the solver from movement
// - a joint disabling collision
// - creating a proxy
// - setting the transform on a body
let B3_MOVED_NODE: UInt32 = 1 << 30
let B3_LEAF_NODE: UInt32 = 1 << 31
let B3_NODE_INDEX_MASK: UInt32 = 0xFFFF_FFFF & ~(B3_MOVED_NODE | B3_LEAF_NODE)

// Used to indicate empty nodes. It also passes as a leaf so that internal node
// processing will naturally skip it.
let B3_EMPTY_NODE: UInt32 = B3_NODE_INDEX_MASK | B3_LEAF_NODE

let B3_ROOT_NODE: Int32 = 0

@inline(__always)
func b3IsLeaf(_ node: b3TreeNode) -> Bool {
    (node.flagIndex & B3_LEAF_NODE) == B3_LEAF_NODE
}

@inline(__always)
func b3IsNodeMoved(_ node: b3TreeNode) -> Bool {
    (node.flagIndex & B3_MOVED_NODE) == B3_MOVED_NODE
}

@inline(__always)
func b3IsEmptyNode(_ node: b3TreeNode) -> Bool {
    node.flagIndex == B3_EMPTY_NODE
}

@inline(__always)
func b3GetLeftChild(_ node: b3TreeNode) -> Int32 {
    Int32(bitPattern: node.flagIndex & B3_NODE_INDEX_MASK)
}

@inline(__always)
func b3GetProxyId(_ node: b3TreeNode) -> Int32 {
    Int32(bitPattern: node.flagIndex & B3_NODE_INDEX_MASK)
}

@inline(__always)
func b3GetRootPair(_ nodes: UnsafePointer<b3TreeNode>) -> Int32 {
    let root = nodes[Int(B3_ROOT_NODE)]
    return b3IsLeaf(root) ? B3_ROOT_NODE : b3GetLeftChild(root)
}

@inline(__always)
func b3MakeEmptyNode() -> b3TreeNode {
    b3TreeNode(
        aabb: b3AABB(
            lowerBound: b3Vec3(x: .infinity, y: .infinity, z: .infinity),
            upperBound: b3Vec3(x: -.infinity, y: -.infinity, z: -.infinity)
        ),
        flagIndex: B3_EMPTY_NODE,
        height: 0
    )
}

/// A read-only view of a tree's nodes and proxies. With no proxies the
/// queries take the user data from the leaves' shape index and skip the
/// category test.
struct b3TreeView {
    var nodes: UnsafePointer<b3TreeNode>?
    var proxies: UnsafePointer<b3TreeProxy>?

    @inline(__always)
    init(nodes: UnsafePointer<b3TreeNode>? = nil, proxies: UnsafePointer<b3TreeProxy>? = nil) {
        self.nodes = nodes
        self.proxies = proxies
    }
}

@inline(__always)
func b3MakeTreeView(_ tree: b3DynamicTree) -> b3TreeView {
    b3TreeView(
        nodes: UnsafePointer(tree.nodes),
        proxies: UnsafePointer(tree.proxies)
    )
}

@inline(__always)
func b3HasTreeMoved(_ tree: b3DynamicTree) -> Bool {
    b3IsNodeMoved(tree.nodes![Int(B3_ROOT_NODE)])
}

@inline(__always)
func b3NeedsRebuild(_ tree: b3DynamicTree) -> Bool {
    b3IsNodeMoved(tree.nodes![Int(B3_ROOT_NODE)]) || tree.dfsOrdered == false
}

// MARK: Memory, as core.h's macros

/// `b3AllocZero` of `count` elements.
@inline(__always)
private func b3TreeAllocZero<T>(_ type: T.Type, _ count: Int32) -> UnsafeMutablePointer<T>? {
    b3AllocZero(Int(count) * MemoryLayout<T>.stride)?.bindMemory(to: T.self, capacity: Int(count))
}

/// `B3_GROW_ZERO`: a new array holding the old elements, the rest zero.
@inline(__always)
private func b3TreeGrowZero<T>(_ mem: UnsafeMutablePointer<T>?, _ oldCount: Int32, _ newCount: Int32) -> UnsafeMutablePointer<T>? {
    let stride = Int32(MemoryLayout<T>.stride)
    return b3GrowAllocZeroed(UnsafeMutableRawPointer(mem), oldCount * stride, newCount * stride)?
        .bindMemory(to: T.self, capacity: Int(newCount))
}

/// The traversal stack, `T stack[B3_TREE_STACK_SIZE]`.
@inline(__always)
private func b3WithTreeStack<T, R>(_ type: T.Type, _ body: (UnsafeMutablePointer<T>) -> R) -> R {
    withUnsafeTemporaryAllocation(of: T.self, capacity: Int(B3_TREE_STACK_SIZE)) { buffer in
        body(buffer.baseAddress!)
    }
}

// MARK: dynamic_tree.c

// The free sibling pair list is chained through the parent index of their first node. A pair comes from the
// free list when there is one and from the bump pointer otherwise. A rebuild empties the free list, so
// allocations can just bump.
private func b3AllocateSiblingPair(_ tree: inout b3DynamicTree) -> Int32 {
    // Allocate from free list.
    if tree.pairFreeList != B3_NULL_INDEX {
        let pair = tree.pairFreeList
        tree.pairFreeList = tree.parents![Int(pair)]
        return pair
    }

    // Extend the bump allocator if needed.
    if tree.nodeEnd + 2 > tree.nodeCapacity {
        let oldCapacity = tree.nodeCapacity
        var newCapacity = oldCapacity + (oldCapacity >> 1)
        newCapacity += newCapacity & 1
        tree.nodes = b3TreeGrowZero(tree.nodes, oldCapacity, newCapacity)
        tree.parents = b3TreeGrowZero(tree.parents, oldCapacity, newCapacity)
        tree.nodeCapacity = newCapacity

        // The spare has to match, the rebuild allocates it again.
        B3_FREE(tree.swapNodes, b3TreeNode.self, oldCapacity)
        tree.swapNodes = nil
    }

    let pair = tree.nodeEnd
    tree.nodeEnd += 2
    return pair
}

private func b3FreePair(_ tree: inout b3DynamicTree, _ pair: Int32) {
    B3_ASSERT((pair & 1) == 0 && 2 <= pair && pair < tree.nodeEnd)
    let nodes = tree.nodes!
    let parents = tree.parents!
    nodes[Int(pair)] = b3MakeEmptyNode()
    nodes[Int(pair) + 1] = b3MakeEmptyNode()
    parents[Int(pair)] = tree.pairFreeList
    parents[Int(pair) + 1] = B3_NULL_INDEX
    tree.pairFreeList = pair
}

/// Constructing the tree initializes the node pool.
public func b3DynamicTree_Create(_ proxyCapacity: Int32) -> b3DynamicTree {
    let capacity = b3MaxInt(proxyCapacity, 16)

    // All zero, as C's memset, needed for deterministic serialization
    var tree = b3DynamicTree()

    tree.version = B3_DYNAMIC_TREE_VERSION

    // A tree of n proxies has 2n - 1 nodes plus the empty node beside the root
    tree.nodeCapacity = 2 * capacity
    tree.nodes = b3TreeAllocZero(b3TreeNode.self, tree.nodeCapacity)
    tree.parents = b3TreeAllocZero(Int32.self, tree.nodeCapacity)
    tree.pairFreeList = B3_NULL_INDEX

    let nodes = tree.nodes!
    let parents = tree.parents!

    // The root and the empty node always exist
    nodes[Int(B3_ROOT_NODE)] = b3MakeEmptyNode()
    nodes[Int(B3_ROOT_NODE) + 1] = b3MakeEmptyNode()
    parents[Int(B3_ROOT_NODE)] = B3_NULL_INDEX
    parents[Int(B3_ROOT_NODE) + 1] = B3_NULL_INDEX

    // This is the bump index.
    tree.nodeEnd = 2
    tree.dfsOrdered = true

    tree.proxyCapacity = capacity
    tree.proxyCount = 0
    tree.proxies = b3TreeAllocZero(b3TreeProxy.self, tree.proxyCapacity)
    let proxies = tree.proxies!

    // Build a linked list for the free list.
    var i: Int32 = 0
    while i < tree.proxyCapacity - 1 {
        proxies[Int(i)].node = B3_NULL_INDEX
        proxies[Int(i)].next = i + 1
        i += 1
    }

    proxies[Int(tree.proxyCapacity) - 1].node = B3_NULL_INDEX
    proxies[Int(tree.proxyCapacity) - 1].next = B3_NULL_INDEX
    tree.proxyFreeList = 0

    tree.swapNodes = nil
    tree.leafIndices = nil
    tree.leafNodes = nil
    tree.leafBoxes = nil
    tree.leafCenters = nil
    tree.binIndices = nil
    tree.rebuildCapacity = 0

    return tree
}

/// Destroy the tree, freeing the node pool.
public func b3DynamicTree_Destroy(_ tree: inout b3DynamicTree) {
    B3_FREE(tree.nodes, b3TreeNode.self, tree.nodeCapacity)
    B3_FREE(tree.parents, Int32.self, tree.nodeCapacity)
    B3_FREE(tree.proxies, b3TreeProxy.self, tree.proxyCapacity)
    B3_FREE(tree.swapNodes, b3TreeNode.self, tree.nodeCapacity)
    B3_FREE(tree.leafIndices, Int32.self, tree.rebuildCapacity)
    B3_FREE(tree.leafNodes, b3TreeNode.self, tree.rebuildCapacity)
    B3_FREE(tree.leafBoxes, b3AABB.self, tree.rebuildCapacity)
    B3_FREE(tree.leafCenters, b3Vec3.self, tree.rebuildCapacity)
    B3_FREE(tree.binIndices, Int32.self, tree.rebuildCapacity)

    tree = b3DynamicTree()
}

// Allocate a proxy from the pool. Grow the pool if necessary.
private func b3AllocateProxy(_ tree: inout b3DynamicTree) -> Int32 {
    // Expand the pool as needed.
    if tree.proxyFreeList == B3_NULL_INDEX {
        B3_ASSERT(tree.proxyCount == tree.proxyCapacity)

        // The free list is empty. Rebuild a bigger pool.
        // A restored pool can have capacity 1, so guarantee strict growth.
        let oldCapacity = tree.proxyCapacity
        tree.proxyCapacity += b3MaxInt(oldCapacity >> 1, 1)
        tree.proxies = b3TreeGrowZero(tree.proxies, oldCapacity, tree.proxyCapacity)
        let proxies = tree.proxies!

        // Build a linked list for the free list.
        var i = oldCapacity
        while i < tree.proxyCapacity - 1 {
            proxies[Int(i)].node = B3_NULL_INDEX
            proxies[Int(i)].next = i + 1
            i += 1
        }

        proxies[Int(tree.proxyCapacity) - 1].node = B3_NULL_INDEX
        proxies[Int(tree.proxyCapacity) - 1].next = B3_NULL_INDEX
        tree.proxyFreeList = oldCapacity
    }

    // Peel a proxy off the free list.
    let proxies = tree.proxies!
    let proxyIndex = tree.proxyFreeList
    tree.proxyFreeList = proxies[Int(proxyIndex)].next
    proxies[Int(proxyIndex)] = b3TreeProxy()
    proxies[Int(proxyIndex)].node = B3_NULL_INDEX
    proxies[Int(proxyIndex)].next = B3_NULL_INDEX
    tree.proxyCount += 1
    return proxyIndex
}

// Return a proxy to the pool.
private func b3FreeProxy(_ tree: inout b3DynamicTree, _ proxyId: Int32) {
    B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)
    B3_ASSERT(0 < tree.proxyCount)
    let proxies = tree.proxies!
    proxies[Int(proxyId)].node = B3_NULL_INDEX
    proxies[Int(proxyId)].next = tree.proxyFreeList
    tree.proxyFreeList = proxyId
    tree.proxyCount -= 1
}

@inline(__always)
private func b3GetNodeHeight(_ node: b3TreeNode) -> Int32 {
    b3IsLeaf(node) ? 0 : node.height
}

// The internal node above a children pair
@inline(__always)
private func b3MakeInternalNode(_ nodes: UnsafePointer<b3TreeNode>, _ pair: Int32) -> b3TreeNode {
    let c1 = nodes[Int(pair)]
    let c2 = nodes[Int(pair) + 1]

    var node = b3TreeNode()
    b3StoreAABBV(&node.aabb, b3UnionPairV(nodes + Int(pair)), true)
    node.flagIndex = UInt32(bitPattern: pair) | ((c1.flagIndex | c2.flagIndex) & B3_MOVED_NODE)
    node.height = 1 + b3MaxInt(b3GetNodeHeight(c1), b3GetNodeHeight(c2))
    return node
}

@inline(__always)
private func b3MakeLeafNode(_ aabb: b3AABB, _ proxyId: Int32, _ userData: UInt64, _ moved: Bool) -> b3TreeNode {
    var node = b3TreeNode()
    node.aabb = aabb
    node.flagIndex = UInt32(bitPattern: proxyId) | B3_LEAF_NODE | (moved ? B3_MOVED_NODE : 0)
    node.shapeIndex = Int32(truncatingIfNeeded: userData)
    return node
}

// A node landed at a new index, so tell what hangs below it
@inline(__always)
private func b3LinkChildren(_ tree: inout b3DynamicTree, _ nodeIndex: Int32) {
    let node = tree.nodes![Int(nodeIndex)]
    if b3IsLeaf(node) {
        tree.proxies![Int(b3GetProxyId(node))].node = nodeIndex
    } else {
        let pair = b3GetLeftChild(node)
        tree.parents![Int(pair)] = nodeIndex
        tree.parents![Int(pair) + 1] = nodeIndex
    }
}

// The sweep refit visits indices from high to low, so it needs every child above its parent
@inline(__always)
private func b3IsNodeOrdered(_ nodes: UnsafePointer<b3TreeNode>, _ nodeIndex: Int32) -> Bool {
    let node = nodes[Int(nodeIndex)]
    return b3IsLeaf(node) || nodeIndex < b3GetLeftChild(node)
}

// Greedy algorithm for sibling selection using the SAH
// We have three nodes A-(B,C) and want to add a leaf D, there are three choices.
// 1: make a new parent for A and D : E-(A-(B,C), D)
// 2: associate D with B
//   a: B is a leaf : A-(E-(B,D), C)
//   b: B is an internal node: A-(B{D},C)
// 3: associate D with C
//   a: C is a leaf : A-(B, E-(C,D))
//   b: C is an internal node: A-(B, C{D})
// All of these have a clear cost except when B or C is an internal node. Hence we need to be greedy.

// The cost for cases 1, 2a, and 3a can be computed using the sibling cost formula.
// cost of sibling H = area(union(H, D)) + increased area of ancestors

// Suppose B (or C) is an internal node, then the lowest cost would be one of two cases:
// case1: D becomes a sibling of B
// case2: D becomes a descendant of B along with a new internal node of area(D).
private func b3FindBestSibling(_ tree: b3DynamicTree, _ boxD: b3AABB) -> Int32 {
    let centerD = b3AABB_Center(boxD)
    let areaD = b3Perimeter(boxD)

    let nodes = tree.nodes!
    var nodeIndex = B3_ROOT_NODE

    if b3IsLeaf(nodes[Int(nodeIndex)]) {
        return nodeIndex
    }

    let rootBox = nodes[Int(nodeIndex)].aabb

    // Area of current node
    var areaBase = b3Perimeter(rootBox)

    // Area of inflated node
    var directCost = b3Perimeter(b3AABB_Union(rootBox, boxD))
    var inheritedCost: Float = 0.0

    var bestSibling = nodeIndex
    var bestCost = directCost

    // Descend the tree, following a single greedy path.
    while true {
        let child1 = b3GetLeftChild(nodes[Int(nodeIndex)])
        let child2 = child1 + 1

        // Cost of creating a new parent for this node and the new leaf
        let cost = directCost + inheritedCost

        // Sometimes there are multiple identical costs within tolerance.
        // This breaks the ties using the centroid distance.
        if cost < bestCost {
            bestSibling = nodeIndex
            bestCost = cost
        }

        // Inheritance cost seen by children
        inheritedCost += directCost - areaBase

        let leaf1 = b3IsLeaf(nodes[Int(child1)])
        let leaf2 = b3IsLeaf(nodes[Int(child2)])

        // Cost of descending into child 1
        var lowerCost1 = FLT_MAX
        let box1 = nodes[Int(child1)].aabb
        let directCost1 = b3Perimeter(b3AABB_Union(box1, boxD))
        var area1: Float = 0.0
        if leaf1 {
            // Child 1 is a leaf
            // Cost of creating new node and increasing area of node P
            let cost1 = directCost1 + inheritedCost
            if cost1 < bestCost {
                bestSibling = child1
                bestCost = cost1
            }
        } else {
            // Child 1 is an internal node
            area1 = b3Perimeter(box1)

            // Lower bound cost of inserting under child 1. The minimum accounts for two possibilities:
            // 1. Child1 could be the sibling with cost1 = inheritedCost + directCost1
            // 2. A descendant of child1 could be the sibling with the lower bound cost of
            //       cost1 = inheritedCost + (directCost1 - area1) + areaD
            // This minimum here leads to the minimum of these two costs.
            lowerCost1 = inheritedCost + directCost1 + b3MinFloat(areaD - area1, 0.0)
        }

        // Cost of descending into child 2
        var lowerCost2 = FLT_MAX
        let box2 = nodes[Int(child2)].aabb
        let directCost2 = b3Perimeter(b3AABB_Union(box2, boxD))
        var area2: Float = 0.0
        if leaf2 {
            let cost2 = directCost2 + inheritedCost
            if cost2 < bestCost {
                bestSibling = child2
                bestCost = cost2
            }
        } else {
            area2 = b3Perimeter(box2)
            lowerCost2 = inheritedCost + directCost2 + b3MinFloat(areaD - area2, 0.0)
        }

        if leaf1 && leaf2 {
            break
        }

        // Can the cost possibly be decreased?
        if bestCost <= lowerCost1 && bestCost <= lowerCost2 {
            break
        }

        if lowerCost1 == lowerCost2 && leaf1 == false {
            B3_ASSERT(lowerCost1 < FLT_MAX)
            B3_ASSERT(lowerCost2 < FLT_MAX)

            // No clear choice based on lower bound surface area. This can happen when both
            // children fully contain D. Fall back to node distance.
            let d1 = b3Sub(b3AABB_Center(box1), centerD)
            let d2 = b3Sub(b3AABB_Center(box2), centerD)
            lowerCost1 = b3LengthSquared(d1)
            lowerCost2 = b3LengthSquared(d2)
        }

        // Descend
        if lowerCost1 < lowerCost2 && leaf1 == false {
            nodeIndex = child1
            areaBase = area1
            directCost = directCost1
        } else {
            nodeIndex = child2
            areaBase = area2
            directCost = directCost2
        }
    }

    return bestSibling
}

// Swap a child of A with a grandchild under the other child.
// Example swapping B with G:
// (A (B (D E) C (F G)) -> (A (G) C (F B (D E))
private func b3SwapNodes(_ tree: inout b3DynamicTree, _ iDown: Int32, _ iUp: Int32) {
    let nodes = tree.nodes!
    B3_SWAP(&nodes[Int(iDown)], &nodes[Int(iUp)])
    b3LinkChildren(&tree, iDown)
    b3LinkChildren(&tree, iUp)

    if b3IsNodeOrdered(nodes, iDown) == false || b3IsNodeOrdered(nodes, iUp) == false {
        tree.dfsOrdered = false
    }

    // The sibling of the node that went down holds a different subtree now
    let iC = iDown ^ 1
    nodes[Int(iC)] = b3MakeInternalNode(nodes, b3GetLeftChild(nodes[Int(iC)]))
}

// Perform a left or right rotation if node A is imbalanced.
// Tree: (A (B (D E) C (F G))
private func b3RotateNodes(_ tree: inout b3DynamicTree, _ iA: Int32) {
    let nodes = tree.nodes!
    let A = nodes[Int(iA)]
    B3_ASSERT(b3IsLeaf(A) == false)

    let iB = b3GetLeftChild(A)
    let iC = iB + 1
    let B = nodes[Int(iB)]
    let C = nodes[Int(iC)]

    let leafB = b3IsLeaf(B)
    let leafC = b3IsLeaf(C)
    if leafB && leafC {
        return
    }

    var bestDown = B3_NULL_INDEX
    var bestUp = B3_NULL_INDEX
    var bestDelta: Float = 0.0

    if leafC == false {
        // Swap B with F or G
        let iF = b3GetLeftChild(C)
        let iG = iF + 1
        let areaC = b3Perimeter(C.aabb)

        // B <-> F then C (B G)
        let deltaBF = b3Perimeter(b3UnionV(B.aabb, nodes[Int(iG)].aabb)) - areaC
        if deltaBF < bestDelta {
            bestDown = iB
            bestUp = iF
            bestDelta = deltaBF
        }

        // B <-> G then C (F B)
        let deltaBG = b3Perimeter(b3UnionV(B.aabb, nodes[Int(iF)].aabb)) - areaC
        if deltaBG < bestDelta {
            bestDown = iB
            bestUp = iG
            bestDelta = deltaBG
        }
    }

    if leafB == false {
        // Swap C with D or E
        let iD = b3GetLeftChild(B)
        let iE = iD + 1
        let areaB = b3Perimeter(B.aabb)

        // C <-> D then B (C E)
        let deltaCD = b3Perimeter(b3UnionV(C.aabb, nodes[Int(iE)].aabb)) - areaB
        if deltaCD < bestDelta {
            bestDown = iC
            bestUp = iD
            bestDelta = deltaCD
        }

        // C <-> E then B (D C)
        let deltaCE = b3Perimeter(b3UnionV(C.aabb, nodes[Int(iD)].aabb)) - areaB
        if deltaCE < bestDelta {
            bestDown = iC
            bestUp = iE
            bestDelta = deltaCE
        }
    }

    if bestDown != B3_NULL_INDEX {
        b3SwapNodes(&tree, bestDown, bestUp)
    }
}

private func b3InsertLeaf(_ tree: inout b3DynamicTree, _ aabb: b3AABB, _ proxyId: Int32, _ moved: Bool, _ shouldRotate: Bool) {
    let proxy = tree.proxies! + Int(proxyId)
    let leaf = b3MakeLeafNode(aabb, proxyId, proxy.pointee.userData, moved)

    if b3IsEmptyNode(tree.nodes![Int(B3_ROOT_NODE)]) {
        tree.nodes![Int(B3_ROOT_NODE)] = leaf
        proxy.pointee.node = B3_ROOT_NODE
        return
    }

    let sibling = b3FindBestSibling(tree, aabb)

    // The sibling's position becomes the new parent. The sibling moves down into a new pair
    // beside the leaf, which puts it below its own children when it is internal.
    let pair = b3AllocateSiblingPair(&tree)
    let nodes = tree.nodes!
    let parents = tree.parents!

    nodes[Int(pair)] = nodes[Int(sibling)]
    nodes[Int(pair) + 1] = leaf
    parents[Int(pair)] = sibling
    parents[Int(pair) + 1] = sibling
    b3LinkChildren(&tree, pair)
    // The proxy array doesn't move: only the node arrays grow here.
    tree.proxies![Int(proxyId)].node = pair + 1

    nodes[Int(sibling)] = b3MakeInternalNode(nodes, pair)

    if b3IsNodeOrdered(nodes, sibling) == false || b3IsNodeOrdered(nodes, pair) == false {
        tree.dfsOrdered = false
    }

    // Walk back up the tree refitting ancestors, the root included.
    var index = sibling
    while index != B3_NULL_INDEX {
        if shouldRotate {
            b3RotateNodes(&tree, index)
        }

        nodes[Int(index)] = b3MakeInternalNode(nodes, b3GetLeftChild(nodes[Int(index)]))
        index = parents[Int(index)]
    }
}

private func b3RemoveLeaf(_ tree: inout b3DynamicTree, _ proxyId: Int32) {
    let nodes = tree.nodes!
    let parents = tree.parents!

    let leaf = tree.proxies![Int(proxyId)].node
    B3_ASSERT(0 <= leaf && leaf < tree.nodeEnd)
    B3_ASSERT(b3IsLeaf(nodes[Int(leaf)]) && b3GetProxyId(nodes[Int(leaf)]) == proxyId)

    if leaf == B3_ROOT_NODE {
        nodes[Int(B3_ROOT_NODE)] = b3MakeEmptyNode()
        return
    }

    // The sibling takes the parent's position and the pair is freed. This keeps the order,
    // the sibling only moves down.
    let parent = parents[Int(leaf)]
    nodes[Int(parent)] = nodes[Int(leaf ^ 1)]
    b3LinkChildren(&tree, parent)
    b3FreePair(&tree, leaf & ~1)

    // Update ancestors.
    var index = parents[Int(parent)]
    while index != B3_NULL_INDEX {
        nodes[Int(index)] = b3MakeInternalNode(nodes, b3GetLeftChild(nodes[Int(index)]))
        index = parents[Int(index)]
    }
}

// Create a proxy in the tree as a leaf node. We return the index of the node instead of a pointer so that we can grow
// the node pool.
func b3CreateTreeProxyInternal(_ tree: inout b3DynamicTree, _ aabb: b3AABB, _ categoryBits: UInt64, _ userData: UInt64, _ markMoved: Bool) -> Int32 {
    B3_VALIDATE(b3IsValidAABB(aabb))

    let proxyId = b3AllocateProxy(&tree)

    let proxy = tree.proxies! + Int(proxyId)
    proxy.pointee.categoryBits = categoryBits
    proxy.pointee.userData = userData

    let shouldRotate = true
    b3InsertLeaf(&tree, aabb, proxyId, markMoved, shouldRotate)

    return proxyId
}

/// Create a proxy. Provide an AABB and a userData value.
public func b3DynamicTree_CreateProxy(_ tree: inout b3DynamicTree, _ aabb: b3AABB, _ categoryBits: UInt64, _ userData: UInt64) -> Int32 {
    b3CreateTreeProxyInternal(&tree, aabb, categoryBits, userData, false)
}

/// Destroy a proxy. This asserts if the id is invalid.
public func b3DynamicTree_DestroyProxy(_ tree: inout b3DynamicTree, _ proxyId: Int32) {
    B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)

    b3RemoveLeaf(&tree, proxyId)
    b3FreeProxy(&tree, proxyId)
}

/// Get the number of proxies created
public func b3DynamicTree_GetProxyCount(_ tree: b3DynamicTree) -> Int32 {
    tree.proxyCount
}

func b3DynamicTree_MoveProxyInternal(_ tree: inout b3DynamicTree, _ proxyId: Int32, _ aabb: b3AABB, _ markMoved: Bool) {
    B3_VALIDATE(b3IsValidAABB(aabb))
    B3_VALIDATE(aabb.upperBound.x - aabb.lowerBound.x < B3_HUGE)
    B3_VALIDATE(aabb.upperBound.y - aabb.lowerBound.y < B3_HUGE)
    B3_VALIDATE(aabb.upperBound.z - aabb.lowerBound.z < B3_HUGE)
    B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)

    b3RemoveLeaf(&tree, proxyId)

    let shouldRotate = false
    b3InsertLeaf(&tree, aabb, proxyId, markMoved, shouldRotate)
}

/// Move a proxy to a new AABB by removing and reinserting into the tree.
public func b3DynamicTree_MoveProxy(_ tree: inout b3DynamicTree, _ proxyId: Int32, _ aabb: b3AABB) {
    b3DynamicTree_MoveProxyInternal(&tree, proxyId, aabb, false)
}

/// Enlarge a proxy and enlarge ancestors as necessary.
public func b3DynamicTree_EnlargeProxy(_ tree: inout b3DynamicTree, _ proxyId: Int32, _ aabb: b3AABB) {
    B3_VALIDATE(b3IsValidAABB(aabb))
    B3_VALIDATE(aabb.upperBound.x - aabb.lowerBound.x < B3_HUGE)
    B3_VALIDATE(aabb.upperBound.y - aabb.lowerBound.y < B3_HUGE)
    B3_VALIDATE(aabb.upperBound.z - aabb.lowerBound.z < B3_HUGE)
    B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)

    let nodes = tree.nodes!
    let parents = tree.parents!

    var index = tree.proxies![Int(proxyId)].node
    var node = nodes + Int(index)
    B3_ASSERT(b3IsLeaf(node.pointee))

    // Caller must ensure this
    B3_VALIDATE(b3AABB_Contains(node.pointee.aabb, aabb) == false)

    node.pointee.aabb = aabb
    node.pointee.flagIndex |= B3_MOVED_NODE

    index = parents[Int(index)]
    while index != B3_NULL_INDEX {
        node = nodes + Int(index)
        let changed = b3EnlargeAABB(&node.pointee.aabb, aabb)

        // This is marked to ensure the root is marked in this loop or the one below.
        node.pointee.flagIndex |= B3_MOVED_NODE

        index = parents[Int(index)]

        if changed == false {
            break
        }
    }

    // Mark all the way up to the root.
    while index != B3_NULL_INDEX {
        node = nodes + Int(index)
        if node.pointee.flagIndex & B3_MOVED_NODE != 0 {
            // Early out because this ancestor was previously ascended and marked as moved.
            break
        }

        node.pointee.flagIndex |= B3_MOVED_NODE
        index = parents[Int(index)]
    }
}

/// Modify the category bits on a proxy. This is an expensive operation.
public func b3DynamicTree_SetCategoryBits(_ tree: inout b3DynamicTree, _ proxyId: Int32, _ categoryBits: UInt64) {
    B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)
    tree.proxies![Int(proxyId)].categoryBits = categoryBits
}

/// Get the category bits on a proxy.
public func b3DynamicTree_GetCategoryBits(_ tree: b3DynamicTree, _ proxyId: Int32) -> UInt64 {
    B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)
    return tree.proxies![Int(proxyId)].categoryBits
}

/// Get the height of the binary tree.
public func b3DynamicTree_GetHeight(_ tree: b3DynamicTree) -> Int32 {
    b3GetNodeHeight(tree.nodes![Int(B3_ROOT_NODE)])
}

// The area ratio is the thing that SAH seeks to minimize. SAH
// cannot do anything about leaf boxes or the root box. It seeks
// to minimize the area of all non-root internal nodes. Divide this
// by the root area to make the metric non-dimensional.
// So this becomes a meaningful measure of tree quality.
/// Get the ratio of the sum of the node areas to the root area.
public func b3DynamicTree_GetAreaRatio(_ tree: b3DynamicTree) -> Float {
    if tree.proxyCount == 0 {
        return 0.0
    }

    let nodes = tree.nodes!
    let rootArea = b3Perimeter(nodes[Int(B3_ROOT_NODE)].aabb)
    if rootArea <= 0.0 {
        return 0.0
    }

    // Free nodes and the empty node are leaf tagged.
    var internalArea: Float = 0.0
    let nodeEnd = tree.nodeEnd
    var i: Int32 = 2
    while i < nodeEnd {
        if b3IsLeaf(nodes[Int(i)]) == false {
            internalArea += b3Perimeter(nodes[Int(i)].aabb)
        }
        i += 1
    }

    return internalArea / rootArea
}

/// Get the bounding box that contains the entire tree
public func b3DynamicTree_GetRootBounds(_ tree: b3DynamicTree) -> b3AABB {
    if tree.proxyCount == 0 {
        return b3AABB(lowerBound: b3Vec3_zero, upperBound: b3Vec3_zero)
    }

    return tree.nodes![Int(B3_ROOT_NODE)].aabb
}

// MARK: Validation

private func b3ValidateSubtree(_ tree: b3DynamicTree, _ nodeIndex: Int32, _ leafCount: inout Int32) -> Int32 {
    B3_ASSERT(0 <= nodeIndex && nodeIndex < tree.nodeEnd)
    let node = tree.nodes![Int(nodeIndex)]
    B3_ASSERT(b3IsEmptyNode(node) == false)
    B3_ASSERT(b3IsValidAABB(node.aabb))

    if b3IsLeaf(node) {
        let proxyId = b3GetProxyId(node)
        B3_ASSERT(0 <= proxyId && proxyId < tree.proxyCapacity)
        B3_ASSERT(tree.proxies![Int(proxyId)].node == nodeIndex)
        B3_ASSERT(Int32(truncatingIfNeeded: tree.proxies![Int(proxyId)].userData) == node.shapeIndex)
        leafCount += 1
        return 0
    }

    let pair = b3GetLeftChild(node)
    B3_ASSERT((pair & 1) == 0 && 2 <= pair && pair < tree.nodeEnd)
    B3_ASSERT(tree.parents![Int(pair)] == nodeIndex)
    B3_ASSERT(tree.parents![Int(pair) + 1] == nodeIndex)
    B3_ASSERT(tree.dfsOrdered == false || nodeIndex < pair)

    let c1 = tree.nodes![Int(pair)]
    let c2 = tree.nodes![Int(pair) + 1]
    B3_ASSERT(b3AABB_Contains(node.aabb, c1.aabb))
    B3_ASSERT(b3AABB_Contains(node.aabb, c2.aabb))
    B3_ASSERT(b3IsNodeMoved(node) == (b3IsNodeMoved(c1) || b3IsNodeMoved(c2)))

    // A bad tree can stack overflow, but that is validation on its own.
    let height1 = b3ValidateSubtree(tree, pair, &leafCount)
    let height2 = b3ValidateSubtree(tree, pair + 1, &leafCount)
    let height = 1 + b3MaxInt(height1, height2)
    B3_ASSERT(node.height == height)
    return height
}

/// The body of `b3DynamicTree_Validate` under `B3_ENABLE_VALIDATION`,
/// asserting, so it checks in debug builds whatever the setting.
func b3DynamicTree_ValidateAlways(_ tree: b3DynamicTree) {
    B3_ASSERT(2 <= tree.nodeEnd && tree.nodeEnd <= tree.nodeCapacity)
    B3_ASSERT((tree.nodeEnd & 1) == 0)
    B3_ASSERT(tree.parents![Int(B3_ROOT_NODE)] == B3_NULL_INDEX)
    B3_ASSERT(b3IsEmptyNode(tree.nodes![Int(B3_ROOT_NODE) + 1]))

    var freePairCount: Int32 = 0
    var pair = tree.pairFreeList
    while pair != B3_NULL_INDEX {
        B3_ASSERT((pair & 1) == 0 && 2 <= pair && pair < tree.nodeEnd)
        B3_ASSERT(b3IsEmptyNode(tree.nodes![Int(pair)]))
        B3_ASSERT(b3IsEmptyNode(tree.nodes![Int(pair) + 1]))
        pair = tree.parents![Int(pair)]
        freePairCount += 1
        B3_ASSERT(2 * freePairCount < tree.nodeEnd)
    }

    // Validate proxy free list.
    var freeProxyCount: Int32 = 0
    var freeIndex = tree.proxyFreeList
    while freeIndex != B3_NULL_INDEX {
        B3_ASSERT(0 <= freeIndex && freeIndex < tree.proxyCapacity)
        B3_ASSERT(tree.proxies![Int(freeIndex)].node == B3_NULL_INDEX)
        freeIndex = tree.proxies![Int(freeIndex)].next
        freeProxyCount += 1
    }
    B3_ASSERT(tree.proxyCount + freeProxyCount == tree.proxyCapacity)

    B3_ASSERT(tree.nodeEnd == 2 * b3MaxInt(tree.proxyCount, 1) + 2 * freePairCount)

    if tree.proxyCount == 0 {
        B3_ASSERT(b3IsEmptyNode(tree.nodes![Int(B3_ROOT_NODE)]))
        return
    }

    var leafCount: Int32 = 0
    _ = b3ValidateSubtree(tree, B3_ROOT_NODE, &leafCount)
    B3_ASSERT(leafCount == tree.proxyCount)
}

/// The body of `b3DynamicTree_ValidateNoMoved` under `B3_ENABLE_VALIDATION`.
func b3DynamicTree_ValidateNoMovedAlways(_ tree: b3DynamicTree) {
    let nodes = tree.nodes!
    let nodeEnd = tree.nodeEnd
    var i: Int32 = 0
    while i < nodeEnd {
        B3_ASSERT(b3IsNodeMoved(nodes[Int(i)]) == false)
        i += 1
    }
}

/// Validate this tree. For testing. Box3D's `B3_ENABLE_VALIDATION`: the
/// `BOX3D_VALIDATE` compilation condition in a debug build, off otherwise,
/// as in Box3D's default build.
public func b3DynamicTree_Validate(_ tree: b3DynamicTree) {
    #if BOX3D_VALIDATE && DEBUG
    b3DynamicTree_ValidateAlways(tree)
    #endif
}

/// Validate this tree has no enlarged AABBs. For testing.
public func b3DynamicTree_ValidateNoMoved(_ tree: b3DynamicTree) {
    #if BOX3D_VALIDATE && DEBUG
    b3DynamicTree_ValidateNoMovedAlways(tree)
    #endif
}

/// Get the number of bytes used by this tree
public func b3DynamicTree_GetByteCount(_ tree: b3DynamicTree) -> Int32 {
    var size = MemoryLayout<b3DynamicTree>.stride
    size += Int(tree.nodeCapacity) * MemoryLayout<b3TreeNode>.stride
    size += Int(tree.nodeCapacity) * MemoryLayout<Int32>.stride
    size += Int(tree.proxyCapacity) * MemoryLayout<b3TreeProxy>.stride
    size += tree.swapNodes == nil ? 0 : Int(tree.nodeCapacity) * MemoryLayout<b3TreeNode>.stride

    // leafIndices
    size += Int(tree.rebuildCapacity) * MemoryLayout<Int32>.stride
    // leafNodes
    size += Int(tree.rebuildCapacity) * MemoryLayout<b3TreeNode>.stride
    // leafBoxes
    size += Int(tree.rebuildCapacity) * MemoryLayout<b3AABB>.stride
    // leafCenters
    size += Int(tree.rebuildCapacity) * MemoryLayout<b3Vec3>.stride
    // binIndices
    size += Int(tree.rebuildCapacity) * MemoryLayout<Int32>.stride

    return Int32(truncatingIfNeeded: size)
}

// MARK: Queries

@inline(__always)
private func b3TestCategory(_ categoryBits: UInt64, _ maskBits: UInt64, _ requireAllBits: Bool) -> Bool {
    requireAllBits ? (categoryBits & maskBits) == maskBits : (categoryBits & maskBits) != 0
}

@inline(__always)
private func b3LoadNodeFlags(_ node: UnsafePointer<b3TreeNode>, _ relaxedFlags: Bool) -> UInt32 {
    relaxedFlags ? b3AtomicLoadU32Raw(node.pointee.flagIndex) : node.pointee.flagIndex
}

@inline(__always)
private func b3QueryTreeView(
    _ view: b3TreeView, _ aabb: b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeQueryCallbackFcn, _ hasProxies: Bool, _ relaxedFlags: Bool
) -> b3TreeStats {
    var result = b3TreeStats()

    let nodes = view.nodes!

    let rootFlags = b3LoadNodeFlags(nodes + Int(B3_ROOT_NODE), relaxedFlags)
    if rootFlags == B3_EMPTY_NODE {
        return result
    }

    return b3WithTreeStack(Int32.self) { stack in
        var stackCount = 0
        stack[stackCount] = (rootFlags & B3_LEAF_NODE) != 0 ? B3_ROOT_NODE : Int32(bitPattern: rootFlags & B3_NODE_INDEX_MASK)
        stackCount += 1

        let boxv = b3LoadAABBV(aabb)

        while stackCount > 0 {
            stackCount -= 1
            let pair = Int(stack[stackCount])
            result.nodeVisits += 1

            for i in 0 ..< 2 {
                let node = nodes + pair + i
                if b3OverlapNode(boxv, node) == false {
                    continue
                }

                let flags = b3LoadNodeFlags(node, relaxedFlags)
                if flags & B3_LEAF_NODE != 0 {
                    let proxyId = Int32(bitPattern: flags & B3_NODE_INDEX_MASK)
                    var userData = UInt64(UInt32(bitPattern: node.pointee.shapeIndex))
                    if hasProxies {
                        let proxy = view.proxies![Int(proxyId)]
                        if b3TestCategory(proxy.categoryBits, maskBits, requireAllBits) == false {
                            continue
                        }
                        userData = proxy.userData
                    }

                    let proceed = callback(proxyId, userData)
                    result.leafVisits += 1

                    if proceed == false {
                        return result
                    }
                } else {
                    if stackCount < Int(B3_TREE_STACK_SIZE) - 1 {
                        stack[stackCount] = Int32(bitPattern: flags & B3_NODE_INDEX_MASK)
                        stackCount += 1
                    } else {
                        B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE) - 1)
                    }
                }
            }
        }

        return result
    }
}

@inline(__always)
private func b3DistanceToNodeSqr(_ point: b3Vec3, _ node: b3TreeNode) -> Float {
    let r = b3Sub(point, b3Clamp(point, node.aabb.lowerBound, node.aabb.upperBound))
    return b3Dot(r, r)
}

private struct b3QueryClosestItem {
    var nodeIndex: Int32
    var distanceToNodeSqr: Float
}

@inline(__always)
private func b3QueryClosestTreeView(
    _ view: b3TreeView, _ point: b3Vec3, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeQueryClosestCallbackFcn, _ minDistanceSqr: inout Float, _ hasProxies: Bool
) -> b3TreeStats {
    var result = b3TreeStats()

    let nodes = view.nodes!

    if b3IsEmptyNode(nodes[Int(B3_ROOT_NODE)]) {
        return result
    }

    var minSqr = minDistanceSqr

    result = b3WithTreeStack(b3QueryClosestItem.self) { stack in
        var stackCount = 0

        let rootPair = b3GetRootPair(nodes)
        let seed1 = b3QueryClosestItem(
            nodeIndex: rootPair,
            distanceToNodeSqr: b3DistanceToNodeSqr(point, nodes[Int(rootPair)])
        )

        if rootPair == B3_ROOT_NODE {
            stack[stackCount] = seed1
            stackCount += 1
        } else {
            let seed2 = b3QueryClosestItem(
                nodeIndex: rootPair + 1,
                distanceToNodeSqr: b3DistanceToNodeSqr(point, nodes[Int(rootPair) + 1])
            )

            // Ensure we iterate the closest child first as we pop off the stack
            if seed2.distanceToNodeSqr < seed1.distanceToNodeSqr {
                stack[stackCount] = seed1
                stack[stackCount + 1] = seed2
            } else {
                stack[stackCount] = seed2
                stack[stackCount + 1] = seed1
            }
            stackCount += 2
        }

        while stackCount > 0 {
            stackCount -= 1
            let item = stack[stackCount]
            let node = nodes[Int(item.nodeIndex)]
            result.nodeVisits += 1

            if item.distanceToNodeSqr >= minSqr {
                continue
            }

            if b3IsLeaf(node) {
                let proxyId = b3GetProxyId(node)
                var userData = UInt64(UInt32(bitPattern: node.shapeIndex))
                if hasProxies {
                    let proxy = view.proxies![Int(proxyId)]
                    if b3TestCategory(proxy.categoryBits, maskBits, requireAllBits) == false {
                        continue
                    }
                    userData = proxy.userData
                }

                // callback to user code with minimum distance squared so far and proxy id
                let dd = callback(minSqr, proxyId, userData)

                if dd < minSqr {
                    minSqr = dd
                }

                result.leafVisits += 1
                continue
            }

            if stackCount + 2 > Int(B3_TREE_STACK_SIZE) {
                B3_ASSERT(stackCount + 2 <= Int(B3_TREE_STACK_SIZE))
                continue
            }

            let pair = b3GetLeftChild(node)

            // Store the distance to node in the stack instead of recomputing after pop
            let item1 = b3QueryClosestItem(
                nodeIndex: pair,
                distanceToNodeSqr: b3DistanceToNodeSqr(point, nodes[Int(pair)])
            )

            let item2 = b3QueryClosestItem(
                nodeIndex: pair + 1,
                distanceToNodeSqr: b3DistanceToNodeSqr(point, nodes[Int(pair) + 1])
            )

            // Ensure we iterate the closest child first as we pop off the stack
            if item2.distanceToNodeSqr < item1.distanceToNodeSqr {
                stack[stackCount] = item1
                stack[stackCount + 1] = item2
            } else {
                stack[stackCount] = item2
                stack[stackCount + 1] = item1
            }
            stackCount += 2
        }

        return result
    }

    minDistanceSqr = minSqr

    return result
}

// A lot of optimization work went into this. The children of a popped pair are both tested
// before either is followed, then the survivors are ordered so the closer one narrows first.
@inline(__always)
private func b3RayCastTreeView(
    _ view: b3TreeView, _ input: b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeRayCastCallbackFcn, _ hasProxies: Bool, _ relaxedFlags: Bool
) -> b3TreeStats {
    var result = b3TreeStats()

    let nodes = view.nodes!

    let rootFlags = b3LoadNodeFlags(nodes + Int(B3_ROOT_NODE), relaxedFlags)
    if rootFlags == B3_EMPTY_NODE {
        return result
    }

    let p1 = input.origin
    let d = input.translation

    let pv1 = b3LoadV(p1)
    let dv = b3LoadV(d)

    var maxFraction = input.maxFraction

    var p2 = b3MulAdd(p1, maxFraction, d)

    // Build a bounding box for the segment.
    var segmentAABB = b3AABB(lowerBound: b3Min(p1, p2), upperBound: b3Max(p1, p2))
    var boxv = b3LoadAABBV(segmentAABB)

    return b3WithTreeStack(Int32.self) { stack in
        var stackCount = 0
        stack[stackCount] = (rootFlags & B3_LEAF_NODE) != 0 ? B3_ROOT_NODE : Int32(bitPattern: rootFlags & B3_NODE_INDEX_MASK)
        stackCount += 1

        var subInput = input

        while stackCount > 0 {
            stackCount -= 1
            let pair = Int(stack[stackCount])
            result.nodeVisits += 1

            var hit: (UnsafePointer<b3TreeNode>, UnsafePointer<b3TreeNode>) = (nodes, nodes)
            var isLeaf: (Bool, Bool) = (false, false)
            var index: (Int32, Int32) = (0, 0)
            var hitCount = 0
            for i in 0 ..< 2 {
                let node = nodes + pair + i

                if b3OverlapNode(boxv, node) == false {
                    continue
                }

                let nodeAABB = node.pointee.aabb
                let lower = b3LoadV(nodeAABB.lowerBound)
                let upper = b3LoadV(nodeAABB.upperBound)
                if b3TestBoundsRayOverlap(lower, upper, pv1, dv) == false {
                    continue
                }

                let flags = b3LoadNodeFlags(node, relaxedFlags)
                let leaf = (flags & B3_LEAF_NODE) != 0
                let nodeIndex = Int32(bitPattern: flags & B3_NODE_INDEX_MASK)
                if hitCount == 0 {
                    isLeaf.0 = leaf
                    index.0 = nodeIndex
                    hit.0 = node
                } else {
                    isLeaf.1 = leaf
                    index.1 = nodeIndex
                    hit.1 = node
                }
                hitCount += 1
            }

            if hitCount == 2 && isLeaf.0 == false && isLeaf.1 == false {
                let center1 = b3AABB_Center(hit.0.pointee.aabb)
                let center2 = b3AABB_Center(hit.1.pointee.aabb)
                let d1 = b3DistanceSquared(center1, p1)
                let d2 = b3DistanceSquared(center2, p1)

                // Want to push the closest one last. Both have the same isLeaf, so they don't swap.
                if d1 < d2 {
                    hit = (hit.1, hit.0)
                    index = (index.1, index.0)
                }
            }

            for i in 0 ..< hitCount {
                let hitLeaf = i == 0 ? isLeaf.0 : isLeaf.1
                let hitIndex = i == 0 ? index.0 : index.1
                let hitNode = i == 0 ? hit.0 : hit.1
                if hitLeaf {
                    let proxyId = hitIndex
                    var userData = UInt64(UInt32(bitPattern: hitNode.pointee.shapeIndex))
                    if hasProxies {
                        let proxy = view.proxies![Int(proxyId)]
                        if b3TestCategory(proxy.categoryBits, maskBits, requireAllBits) == false {
                            continue
                        }
                        userData = proxy.userData
                    }

                    subInput.maxFraction = maxFraction

                    let value = callback(subInput, proxyId, userData)
                    result.leafVisits += 1

                    // The user may return -1 to indicate this shape should be skipped

                    if value == 0.0 {
                        // The client has terminated the ray cast.
                        return result
                    }

                    if 0.0 < value && value <= maxFraction {
                        // Update segment bounding box.
                        maxFraction = value
                        p2 = b3MulAdd(p1, maxFraction, d)
                        segmentAABB.lowerBound = b3Min(p1, p2)
                        segmentAABB.upperBound = b3Max(p1, p2)
                        boxv = b3LoadAABBV(segmentAABB)
                    }
                } else {
                    if stackCount < Int(B3_TREE_STACK_SIZE) - 1 {
                        stack[stackCount] = hitIndex
                        stackCount += 1
                    } else {
                        B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE) - 1)
                    }
                }
            }
        }

        return result
    }
}

// Follows structure of ray cast with small tweaks to handle a swept box.
@inline(__always)
private func b3BoxCastTreeView(
    _ view: b3TreeView, _ input: b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeBoxCastCallbackFcn, _ hasProxies: Bool, _ relaxedFlags: Bool
) -> b3TreeStats {
    var result = b3TreeStats()

    let nodes = view.nodes!

    let rootFlags = b3LoadNodeFlags(nodes + Int(B3_ROOT_NODE), relaxedFlags)
    if rootFlags == B3_EMPTY_NODE {
        return result
    }

    // The caller folds the shape radius and the world origin into the box
    let originAABB = input.box

    let p1 = b3AABB_Center(originAABB)
    let `extension` = b3AABB_Extents(originAABB)

    let d = input.translation

    let pv1 = b3LoadV(p1)
    let dv = b3LoadV(d)
    let ev = b3LoadV(`extension`)

    var maxFraction = input.maxFraction

    // Build total box for the cast
    var t = b3MulSV(maxFraction, input.translation)
    var totalAABB = b3AABB(
        lowerBound: b3Min(originAABB.lowerBound, b3Add(originAABB.lowerBound, t)),
        upperBound: b3Max(originAABB.upperBound, b3Add(originAABB.upperBound, t))
    )
    var boxv = b3LoadAABBV(totalAABB)

    return b3WithTreeStack(Int32.self) { stack in
        var stackCount = 0
        stack[stackCount] = (rootFlags & B3_LEAF_NODE) != 0 ? B3_ROOT_NODE : Int32(bitPattern: rootFlags & B3_NODE_INDEX_MASK)
        stackCount += 1

        var subInput = input

        while stackCount > 0 {
            stackCount -= 1
            let pair = Int(stack[stackCount])
            result.nodeVisits += 1

            var hit: (UnsafePointer<b3TreeNode>, UnsafePointer<b3TreeNode>) = (nodes, nodes)
            var isLeaf: (Bool, Bool) = (false, false)
            var index: (Int32, Int32) = (0, 0)
            var hitCount = 0
            for i in 0 ..< 2 {
                let node = nodes + pair + i

                if b3OverlapNode(boxv, node) == false {
                    continue
                }

                // radius extension is added to the node in this case
                let nodeAABB = node.pointee.aabb
                let lower = b3SubV(b3LoadV(nodeAABB.lowerBound), ev)
                let upper = b3AddV(b3LoadV(nodeAABB.upperBound), ev)
                if b3TestBoundsRayOverlap(lower, upper, pv1, dv) == false {
                    continue
                }

                let flags = b3LoadNodeFlags(node, relaxedFlags)
                let leaf = (flags & B3_LEAF_NODE) != 0
                let nodeIndex = Int32(bitPattern: flags & B3_NODE_INDEX_MASK)
                if hitCount == 0 {
                    isLeaf.0 = leaf
                    index.0 = nodeIndex
                    hit.0 = node
                } else {
                    isLeaf.1 = leaf
                    index.1 = nodeIndex
                    hit.1 = node
                }
                hitCount += 1
            }

            if hitCount == 2 && isLeaf.0 == false && isLeaf.1 == false {
                let center1 = b3AABB_Center(hit.0.pointee.aabb)
                let center2 = b3AABB_Center(hit.1.pointee.aabb)
                let d1 = b3DistanceSquared(center1, p1)
                let d2 = b3DistanceSquared(center2, p1)

                // Want to push the closest one last. Both have the same isLeaf, so they don't swap.
                if d1 < d2 {
                    hit = (hit.1, hit.0)
                    index = (index.1, index.0)
                }
            }

            for i in 0 ..< hitCount {
                let hitLeaf = i == 0 ? isLeaf.0 : isLeaf.1
                let hitIndex = i == 0 ? index.0 : index.1
                let hitNode = i == 0 ? hit.0 : hit.1
                if hitLeaf {
                    let proxyId = hitIndex
                    var userData = UInt64(UInt32(bitPattern: hitNode.pointee.shapeIndex))
                    if hasProxies {
                        let proxy = view.proxies![Int(proxyId)]
                        if b3TestCategory(proxy.categoryBits, maskBits, requireAllBits) == false {
                            continue
                        }
                        userData = proxy.userData
                    }

                    subInput.maxFraction = maxFraction

                    let value = callback(subInput, proxyId, userData)
                    result.leafVisits += 1

                    if value == 0.0 {
                        // The client has terminated the cast.
                        return result
                    }

                    if 0.0 < value && value < maxFraction {
                        maxFraction = value
                        t = b3MulSV(maxFraction, input.translation)
                        totalAABB.lowerBound = b3Min(originAABB.lowerBound, b3Add(originAABB.lowerBound, t))
                        totalAABB.upperBound = b3Max(originAABB.upperBound, b3Add(originAABB.upperBound, t))
                        boxv = b3LoadAABBV(totalAABB)
                    }
                } else {
                    if stackCount < Int(B3_TREE_STACK_SIZE) - 1 {
                        stack[stackCount] = hitIndex
                        stackCount += 1
                    } else {
                        B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE) - 1)
                    }
                }
            }
        }

        return result
    }
}

@inline(__always)
private func b3QueryDynamicTree(
    _ tree: b3DynamicTree, _ aabb: b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeQueryCallbackFcn, _ relaxedFlags: Bool
) -> b3TreeStats {
    if tree.proxyCount == 0 {
        return b3TreeStats()
    }

    let view = b3MakeTreeView(tree)
    return b3QueryTreeView(view, aabb, maskBits, requireAllBits, callback, true, relaxedFlags)
}

/// Query an AABB for overlapping proxies. The callback receives the proxy id and its user data
/// for each proxy that overlaps the supplied AABB and passes the category test, and returns true
/// if the query should continue.
/// @param requireAllBits true: all mask bits must be in the category bits; false: any one
/// @return performance data
public func b3DynamicTree_Query(
    _ tree: b3DynamicTree, _ aabb: b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool, _ callback: b3TreeQueryCallbackFcn
) -> b3TreeStats {
    b3QueryDynamicTree(tree, aabb, maskBits, requireAllBits, callback, false)
}

/// `b3DynamicTree_Query` reading the node flags with relaxed atomics.
func b3DynamicTree_QueryRelaxed(
    _ tree: b3DynamicTree, _ aabb: b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool, _ callback: b3TreeQueryCallbackFcn
) -> b3TreeStats {
    b3QueryDynamicTree(tree, aabb, maskBits, requireAllBits, callback, true)
}

/// Find the proxy closest to a point. The callback receives the smallest distance squared so
/// far, the proxy id and its user data, and returns the distance squared to the proxy's
/// content. `minDistanceSqr` is the starting bound and receives the smallest distance squared.
/// @return performance data
public func b3DynamicTree_QueryClosest(
    _ tree: b3DynamicTree, _ point: b3Vec3, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeQueryClosestCallbackFcn, _ minDistanceSqr: inout Float
) -> b3TreeStats {
    if tree.proxyCount == 0 {
        return b3TreeStats()
    }

    let view = b3MakeTreeView(tree)
    return b3QueryClosestTreeView(view, point, maskBits, requireAllBits, callback, &minDistanceSqr, true)
}

@inline(__always)
private func b3RayCastDynamicTree(
    _ tree: b3DynamicTree, _ input: b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeRayCastCallbackFcn, _ relaxedFlags: Bool
) -> b3TreeStats {
    if tree.proxyCount == 0 {
        return b3TreeStats()
    }

    let view = b3MakeTreeView(tree)
    return b3RayCastTreeView(view, input, maskBits, requireAllBits, callback, true, relaxedFlags)
}

/// Ray cast against the proxies in the tree. This relies on the callback to perform an exact
/// ray cast in the case where the proxy contains a shape. The callback receives the clipped ray
/// cast input, the proxy id and its user data, and returns the new ray fraction.
/// - return a value of 0 to terminate the ray cast
/// - return a value less than input.maxFraction to clip the ray
/// - return a value of input.maxFraction to continue the ray cast without clipping
/// @return performance data
public func b3DynamicTree_RayCast(
    _ tree: b3DynamicTree, _ input: b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeRayCastCallbackFcn
) -> b3TreeStats {
    b3RayCastDynamicTree(tree, input, maskBits, requireAllBits, callback, false)
}

/// `b3DynamicTree_RayCast` reading the node flags with relaxed atomics.
func b3DynamicTree_RayCastRelaxed(
    _ tree: b3DynamicTree, _ input: b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeRayCastCallbackFcn
) -> b3TreeStats {
    b3RayCastDynamicTree(tree, input, maskBits, requireAllBits, callback, true)
}

@inline(__always)
private func b3BoxCastDynamicTree(
    _ tree: b3DynamicTree, _ input: b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeBoxCastCallbackFcn, _ relaxedFlags: Bool
) -> b3TreeStats {
    if tree.proxyCount == 0 {
        return b3TreeStats()
    }

    let view = b3MakeTreeView(tree)
    return b3BoxCastTreeView(view, input, maskBits, requireAllBits, callback, true, relaxedFlags)
}

/// Sweep an AABB through the tree. The callback receives the clipped cast input, the proxy id
/// and its user data, and returns the new cast fraction, as for `b3DynamicTree_RayCast`.
/// @return performance data
public func b3DynamicTree_BoxCast(
    _ tree: b3DynamicTree, _ input: b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeBoxCastCallbackFcn
) -> b3TreeStats {
    b3BoxCastDynamicTree(tree, input, maskBits, requireAllBits, callback, false)
}

/// `b3DynamicTree_BoxCast` reading the node flags with relaxed atomics.
func b3DynamicTree_BoxCastRelaxed(
    _ tree: b3DynamicTree, _ input: b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeBoxCastCallbackFcn
) -> b3TreeStats {
    b3BoxCastDynamicTree(tree, input, maskBits, requireAllBits, callback, true)
}

func b3TreeView_Query(
    _ view: b3TreeView, _ aabb: b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool, _ callback: b3TreeQueryCallbackFcn
) -> b3TreeStats {
    if view.proxies == nil {
        return b3QueryTreeView(view, aabb, maskBits, requireAllBits, callback, false, false)
    }

    return b3QueryTreeView(view, aabb, maskBits, requireAllBits, callback, true, false)
}

func b3TreeView_QueryClosest(
    _ view: b3TreeView, _ point: b3Vec3, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeQueryClosestCallbackFcn, _ minDistanceSqr: inout Float
) -> b3TreeStats {
    if view.proxies == nil {
        return b3QueryClosestTreeView(view, point, maskBits, requireAllBits, callback, &minDistanceSqr, false)
    }

    return b3QueryClosestTreeView(view, point, maskBits, requireAllBits, callback, &minDistanceSqr, true)
}

func b3TreeView_RayCast(
    _ view: b3TreeView, _ input: b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeRayCastCallbackFcn
) -> b3TreeStats {
    if view.proxies == nil {
        return b3RayCastTreeView(view, input, maskBits, requireAllBits, callback, false, false)
    }

    return b3RayCastTreeView(view, input, maskBits, requireAllBits, callback, true, false)
}

func b3TreeView_BoxCast(
    _ view: b3TreeView, _ input: b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
    _ callback: b3TreeBoxCastCallbackFcn
) -> b3TreeStats {
    if view.proxies == nil {
        return b3BoxCastTreeView(view, input, maskBits, requireAllBits, callback, false, false)
    }

    return b3BoxCastTreeView(view, input, maskBits, requireAllBits, callback, true, false)
}

// MARK: Rebuild

// Median split heuristic
private func b3PartitionMid(_ indices: UnsafeMutablePointer<Int32>, _ centers: UnsafeMutablePointer<b3Vec3>, _ count: Int32) -> Int32 {
    // Handle trivial case
    if count <= 2 {
        return count / 2
    }

    var lowerBound = centers[0]
    var upperBound = centers[0]

    var i = 1
    while i < Int(count) {
        lowerBound = b3Min(lowerBound, centers[i])
        upperBound = b3Max(upperBound, centers[i])
        i += 1
    }

    let d = b3Sub(upperBound, lowerBound)
    let c = b3MulSV(0.5, b3Add(lowerBound, upperBound))

    // The center's coordinate on an axis.
    @inline(__always)
    func coordinate(_ v: b3Vec3, _ axis: Int) -> Float {
        axis == 0 ? v.x : (axis == 1 ? v.y : v.z)
    }

    // Partition longest axis using the Hoare partition scheme
    // https://en.wikipedia.org/wiki/Quicksort
    // https://nicholasvadivelu.com/2021/01/11/array-partition/
    let axis: Int
    if d.x >= d.y && d.x >= d.z {
        axis = 0
    } else if d.y >= d.z {
        axis = 1
    } else {
        axis = 2
    }

    let pivot = coordinate(c, axis)
    var i1 = 0
    var i2 = Int(count)

    while i1 < i2 {
        while i1 < i2 && coordinate(centers[i1], axis) < pivot {
            i1 += 1
        }

        while i1 < i2 && coordinate(centers[i2 - 1], axis) >= pivot {
            i2 -= 1
        }

        if i1 < i2 {
            // Swap indices
            do {
                let temp = indices[i1]
                indices[i1] = indices[i2 - 1]
                indices[i2 - 1] = temp
            }

            // Swap centers
            do {
                let temp = centers[i1]
                centers[i1] = centers[i2 - 1]
                centers[i2 - 1] = temp
            }

            i1 += 1
            i2 -= 1
        }
    }
    B3_ASSERT(i1 == i2)

    if i1 > 0 && i1 < Int(count) {
        return Int32(i1)
    }

    return count / 2
}

// Temporary data used to track the rebuild of a tree node.
private struct b3RebuildItem {
    // Where this node is written and the pair its children go in.
    var nodeIndex: Int32
    var pair: Int32
    var childCount: Int32

    // Leaf indices
    var startIndex: Int32
    var splitIndex: Int32
    var endIndex: Int32
}

private struct b3CopyItem {
    var oldPair: Int32
    var newIndex: Int32
}

// Bump allocate a pair of sibling nodes. Returns index to the first one.
@inline(__always)
private func b3BumpPair(_ tree: inout b3DynamicTree, _ parent: Int32) -> Int32 {
    let pair = tree.nodeEnd
    B3_ASSERT(pair + 2 <= tree.nodeCapacity)
    tree.nodeEnd += 2
    tree.parents![Int(pair)] = parent
    tree.parents![Int(pair) + 1] = parent
    return pair
}

@inline(__always)
private func b3SetLeftChild(_ node: inout b3TreeNode, _ pair: Int32) {
    node.flagIndex = (node.flagIndex & ~B3_NODE_INDEX_MASK) | UInt32(bitPattern: pair)
}

// Copy a retained subtree from the old array into the rebuilt DFS array using
// a bump allocator.
private func b3CopySubtree(_ tree: inout b3DynamicTree, _ node: b3TreeNode, _ newIndex: Int32) {
    var node = node
    let oldNodes = tree.nodes!
    let newNodes = tree.swapNodes!
    let proxies = tree.proxies!

    if b3IsLeaf(node) {
        newNodes[Int(newIndex)] = node
        proxies[Int(b3GetProxyId(node))].node = newIndex
        return
    }

    b3WithTreeStack(b3CopyItem.self) { stack in
        var stackCount = 0

        var oldPair = b3GetLeftChild(node)
        var newPair = b3BumpPair(&tree, newIndex)
        b3SetLeftChild(&node, newPair)

        // Copy the subtree root. This can be a left or right sibling (even or odd).
        newNodes[Int(newIndex)] = node

        while true {
            let pair = newNodes + Int(newPair)

            // Copy the siblings.
            pair[0] = oldNodes[Int(oldPair)]
            pair[1] = oldNodes[Int(oldPair) + 1]

            if b3IsLeaf(pair[1]) {
                // Hook up proxy on right sibling.
                let proxyId = b3GetProxyId(pair[1])
                proxies[Int(proxyId)].node = newPair + 1
            } else {
                // Push the left child of the right sibling.
                if stackCount < Int(B3_TREE_STACK_SIZE) {
                    let leftChild = b3GetLeftChild(pair[1])
                    stack[stackCount] = b3CopyItem(oldPair: leftChild, newIndex: newPair + 1)
                    stackCount += 1
                } else {
                    // todo fail gracefully if the stack runs out in release
                    B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE))
                }
            }

            if b3IsLeaf(pair[0]) == false {
                // Descend into left subtree.
                let leftIndex = newPair
                oldPair = b3GetLeftChild(pair[0])
                newPair = b3BumpPair(&tree, leftIndex)
                b3SetLeftChild(&newNodes[Int(leftIndex)], newPair)
                continue
            }

            // Hook up proxy on left sibling.
            proxies[Int(b3GetProxyId(pair[0]))].node = newPair

            if stackCount == 0 {
                break
            }

            // Descend a right subtree that was previously pushed.
            stackCount -= 1
            let item = stack[stackCount]
            oldPair = item.oldPair
            newPair = b3BumpPair(&tree, item.newIndex)
            b3SetLeftChild(&newNodes[Int(item.newIndex)], newPair)
        }
    }
}

private func b3PlaceLeaf(_ tree: inout b3DynamicTree, _ leaf: b3TreeNode, _ newIndex: Int32) {
    if b3IsLeaf(leaf) {
        tree.swapNodes![Int(newIndex)] = leaf
        tree.proxies![Int(b3GetProxyId(leaf))].node = newIndex
    } else {
        b3CopySubtree(&tree, leaf, newIndex)
    }
}

private func b3BuildTree(_ tree: inout b3DynamicTree, _ leafCount: Int32) {
    let nodes = tree.swapNodes!
    let leaves = tree.leafNodes!
    let leafIndices = tree.leafIndices!
    let leafCenters = tree.leafCenters!

    // Bump allocation into the swap nodes.
    tree.nodeEnd = 2
    nodes[Int(B3_ROOT_NODE) + 1] = b3MakeEmptyNode()
    tree.parents![Int(B3_ROOT_NODE)] = B3_NULL_INDEX
    tree.parents![Int(B3_ROOT_NODE) + 1] = B3_NULL_INDEX

    if leafCount == 1 {
        b3PlaceLeaf(&tree, leaves[Int(leafIndices[0])], B3_ROOT_NODE)
        return
    }

    b3WithTreeStack(b3RebuildItem.self) { stack in
        var top = 0

        let rootPair = b3BumpPair(&tree, B3_ROOT_NODE)
        stack[0] = b3RebuildItem(
            nodeIndex: B3_ROOT_NODE,
            pair: rootPair,
            childCount: -1,
            startIndex: 0,
            splitIndex: b3PartitionMid(leafIndices, leafCenters, leafCount),
            endIndex: leafCount
        )

        while true {
            let item = stack + top
            item.pointee.childCount += 1

            if item.pointee.childCount == 2 {
                // Both children written, so the parent node can be finalized.
                nodes[Int(item.pointee.nodeIndex)] = b3MakeInternalNode(nodes, item.pointee.pair)
                if top == 0 {
                    break
                }

                top -= 1
                continue
            }

            let slot = item.pointee.childCount
            let startIndex = slot == 0 ? item.pointee.startIndex : item.pointee.splitIndex
            let endIndex = slot == 0 ? item.pointee.splitIndex : item.pointee.endIndex
            let count = endIndex - startIndex
            B3_ASSERT(count > 0)

            let nodeIndex = item.pointee.pair + slot
            if count == 1 {
                b3PlaceLeaf(&tree, leaves[Int(leafIndices[Int(startIndex)])], nodeIndex)
                continue
            }

            // todo fail gracefully if the stack runs out in release
            B3_ASSERT(top < Int(B3_TREE_STACK_SIZE) - 1)

            top += 1
            let pair = b3BumpPair(&tree, nodeIndex)
            let split = startIndex + b3PartitionMid(leafIndices + Int(startIndex), leafCenters + Int(startIndex), count)
            stack[top] = b3RebuildItem(
                nodeIndex: nodeIndex,
                pair: pair,
                childCount: -1,
                startIndex: startIndex,
                splitIndex: split,
                endIndex: endIndex
            )
        }
    }
}

// Rebuild the stale parts of the tree. The entire tree is put into DFS order. This makes
// refitting much faster. This is done async with threading, so the cost is hidden.
// Not safe to access tree during this operation.
/// Rebuild the tree while retaining subtrees that haven't changed. Returns the number of boxes sorted.
@discardableResult
public func b3DynamicTree_Rebuild(_ tree: inout b3DynamicTree, _ fullBuild: Bool) -> Int32 {
    let proxyCount = tree.proxyCount
    if proxyCount == 0 {
        return 0
    }

    // An unordered tree is rebuilt even when nothing moved, the sweep refit needs the order
    let nodes = tree.nodes!
    let root = nodes[Int(B3_ROOT_NODE)]
    if fullBuild == false && b3IsNodeMoved(root) == false && tree.dfsOrdered {
        return 0
    }

    if tree.swapNodes == nil {
        tree.swapNodes = b3TreeAllocZero(b3TreeNode.self, tree.nodeCapacity)
    }

    if proxyCount > tree.rebuildCapacity {
        let oldCapacity = tree.rebuildCapacity
        let newCapacity = proxyCount + proxyCount / 2

        B3_FREE(tree.leafIndices, Int32.self, oldCapacity)
        tree.leafIndices = B3_ALLOC(Int32.self, newCapacity)

        B3_FREE(tree.leafNodes, b3TreeNode.self, oldCapacity)
        tree.leafNodes = B3_ALLOC(b3TreeNode.self, newCapacity)

        B3_FREE(tree.leafCenters, b3Vec3.self, oldCapacity)
        tree.leafCenters = B3_ALLOC(b3Vec3.self, newCapacity)

        tree.rebuildCapacity = newCapacity
    }

    let leafIndices = tree.leafIndices!
    let leaves = tree.leafNodes!
    let leafCenters = tree.leafCenters!

    // Gather build leaves. A marked internal node is descended and abandoned in the old array.
    // Everything else is a build leaf, kept subtrees included. A leaf root, or an unmarked root
    // on an unordered array, is the one build leaf.
    let leafCount: Int32 = b3WithTreeStack(Int32.self) { stack in
        var leafCount: Int32 = 0
        var stackCount = 0
        if b3IsLeaf(root) == false && (fullBuild || b3IsNodeMoved(root)) {
            stack[stackCount] = b3GetLeftChild(root)
            stackCount += 1
        } else {
            var node = root
            if fullBuild == false {
                node.flagIndex &= ~B3_MOVED_NODE
            }
            leafIndices[0] = 0
            leaves[0] = node
            leafCenters[0] = b3AABB_Center(node.aabb)
            leafCount = 1
        }

        while stackCount > 0 {
            stackCount -= 1
            let pair = Int(stack[stackCount])
            for i in 0 ..< 2 {
                var node = nodes[pair + i]
                if b3IsLeaf(node) == false && (fullBuild || b3IsNodeMoved(node)) {
                    // todo fail gracefully if the stack runs out in release
                    B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE))
                    stack[stackCount] = b3GetLeftChild(node)
                    stackCount += 1
                    continue
                }

                if fullBuild == false {
                    node.flagIndex &= ~B3_MOVED_NODE
                }
                leafIndices[Int(leafCount)] = leafCount
                leaves[Int(leafCount)] = node
                leafCenters[Int(leafCount)] = b3AABB_Center(node.aabb)
                leafCount += 1
            }
        }

        return leafCount
    }

    B3_ASSERT(0 < leafCount && leafCount <= proxyCount)

    b3BuildTree(&tree, leafCount)

    // The spare is now the tree and the old array is the spare. The build is dense, so the
    // stale tail of the old array sits above the end and is never read.
    B3_SWAP(&tree.nodes, &tree.swapNodes)
    tree.pairFreeList = B3_NULL_INDEX
    tree.dfsOrdered = true

    b3DynamicTree_Validate(tree)
    if fullBuild == false {
        b3DynamicTree_ValidateNoMoved(tree)
    }

    return leafCount
}

// MARK: Moved flags and refit

// Set the moved flag on the ancestors of the proxy. Serial use case.
func b3DynamicTree_MarkProxyMovedSerial(_ tree: inout b3DynamicTree, _ proxyId: Int32) {
    B3_VALIDATE(0 <= proxyId && proxyId < tree.proxyCapacity)

    let nodes = tree.nodes!
    let parents = tree.parents!

    var index = tree.proxies![Int(proxyId)].node
    B3_VALIDATE(0 <= index && index < tree.nodeEnd)
    B3_VALIDATE(b3IsLeaf(nodes[Int(index)]))

    while index != B3_NULL_INDEX {
        nodes[Int(index)].flagIndex |= B3_MOVED_NODE
        index = parents[Int(index)]
    }
}

// Update a proxy AABB and flag the ancestors as moved. Thread-safe using atomics.
func b3DynamicTree_MarkProxyMoved(_ tree: inout b3DynamicTree, _ proxyId: Int32, _ aabb: b3AABB) {
    B3_VALIDATE(0 <= proxyId && proxyId < tree.proxyCapacity)

    let nodes = tree.nodes!
    let parents = tree.parents!

    var index = tree.proxies![Int(proxyId)].node
    B3_VALIDATE(0 <= index && index < tree.nodeEnd)

    var node = nodes + Int(index)
    B3_VALIDATE(b3IsLeaf(node.pointee))
    B3_VALIDATE(b3AABB_Contains(node.pointee.aabb, aabb) == false)

    // This is not raced since it is the leaf.
    node.pointee.aabb = aabb
    node.pointee.flagIndex |= B3_MOVED_NODE

    index = parents[Int(index)]
    while index != B3_NULL_INDEX {
        node = nodes + Int(index)

        // Read first to avoid the FetchOr if possible.
        if b3AtomicLoadU32Raw(node.pointee.flagIndex) & B3_MOVED_NODE != 0 {
            break
        }

        let previousFlags = b3AtomicFetchOrU32(&node.pointee.flagIndex, B3_MOVED_NODE)
        if previousFlags & B3_MOVED_NODE != 0 {
            // Ancestor already visited.
            break
        }

        index = parents[Int(index)]
    }
}

// Clear the moved flags from the entire tree.
func b3DynamicTree_ClearMoved(_ tree: inout b3DynamicTree) {
    let nodes = tree.nodes!

    let root = nodes + Int(B3_ROOT_NODE)
    if b3IsNodeMoved(root.pointee) == false {
        return
    }

    b3AtomicStoreU32Raw(&root.pointee.flagIndex, root.pointee.flagIndex & ~B3_MOVED_NODE)
    if b3IsLeaf(root.pointee) {
        return
    }

    b3WithTreeStack(Int32.self) { stack in
        var stackCount = 0
        stack[stackCount] = b3GetLeftChild(root.pointee)
        stackCount += 1

        while stackCount > 0 {
            stackCount -= 1
            let pair = Int(stack[stackCount])
            for i in 0 ..< 2 {
                let node = nodes + pair + i
                if node.pointee.flagIndex & B3_MOVED_NODE != 0 {
                    b3AtomicStoreU32Raw(&node.pointee.flagIndex, node.pointee.flagIndex & ~B3_MOVED_NODE)
                    if b3IsLeaf(node.pointee) == false {
                        if stackCount < Int(B3_TREE_STACK_SIZE) {
                            stack[stackCount] = b3GetLeftChild(node.pointee)
                            stackCount += 1
                        } else {
                            // Bad stuff will happen if the moved flags don't get cleared.
                            B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE))
                        }
                    }
                }
            }
        }
    }
}

/// Write the ids of the moved proxies to `proxyIds`, which has room for
/// every proxy, and return their count.
func b3DynamicTree_GatherMovedProxies(_ tree: b3DynamicTree, _ proxyIds: UnsafeMutablePointer<Int32>) -> Int32 {
    let nodes = tree.nodes!
    let root = nodes[Int(B3_ROOT_NODE)]
    if b3IsNodeMoved(root) == false {
        return 0
    }

    if b3IsLeaf(root) {
        proxyIds[0] = b3GetProxyId(root)
        return 1
    }

    return b3WithTreeStack(Int32.self) { stack in
        var count = 0
        var stackCount = 0
        stack[stackCount] = b3GetLeftChild(root)
        stackCount += 1

        while stackCount > 0 {
            stackCount -= 1
            let pair = Int(stack[stackCount])
            for i in 0 ..< 2 {
                let node = nodes[pair + i]
                if b3IsNodeMoved(node) == false {
                    continue
                }

                if b3IsLeaf(node) {
                    proxyIds[count] = b3GetProxyId(node)
                    count += 1
                } else {
                    if stackCount < Int(B3_TREE_STACK_SIZE) {
                        stack[stackCount] = b3GetLeftChild(node)
                        stackCount += 1
                    } else {
                        B3_ASSERT(stackCount < Int(B3_TREE_STACK_SIZE))
                    }
                }
            }
        }

        return Int32(count)
    }
}

// Slow refit for unit tests.
private func b3RefitSubtree(_ nodes: UnsafeMutablePointer<b3TreeNode>, _ rootIndex: Int32) {
    let root = nodes[Int(rootIndex)]
    if b3IsLeaf(root) || b3IsNodeMoved(root) == false {
        return
    }

    // Negative entries indicate deferred unions. A parent is pushed before its children so the
    // LIFO order guarantees both children are finished when the union runs.
    b3WithTreeStack(Int32.self) { stack in
        var stackCount = 0
        // ~0 == -1
        stack[0] = ~rootIndex
        stack[1] = b3GetLeftChild(root)
        stack[2] = b3GetLeftChild(root) + 1
        stackCount = 3

        while stackCount > 0 {
            stackCount -= 1
            let item = stack[stackCount]
            if item < 0 {
                let node = nodes + Int(~item)
                let pair = Int(b3GetLeftChild(node.pointee))
                node.pointee.aabb = b3UnionV(nodes[pair].aabb, nodes[pair + 1].aabb)
                continue
            }

            let node = nodes[Int(item)]
            if b3IsLeaf(node) || b3IsNodeMoved(node) == false {
                continue
            }

            if stackCount + 3 <= Int(B3_TREE_STACK_SIZE) {
                let pair = b3GetLeftChild(node)
                stack[stackCount] = ~item
                stack[stackCount + 1] = pair
                stack[stackCount + 2] = pair + 1
                stackCount += 3
            } else {
                B3_ASSERT(stackCount + 3 <= Int(B3_TREE_STACK_SIZE))
            }
        }
    }
}

/// Refit the moved internal nodes to their children's boxes.
func b3DynamicTree_Refit(_ tree: inout b3DynamicTree) {
    if b3HasTreeMoved(tree) == false {
        return
    }

    let nodes = tree.nodes!

    if tree.dfsOrdered == false {
        // This only happens in unit tests.
        b3RefitSubtree(nodes, B3_ROOT_NODE)
        return
    }

    var pair = Int(tree.nodeEnd) - 2
    while pair >= 0 {
        let node = nodes + pair
        let flags1 = node[0].flagIndex
        let flags2 = node[1].flagIndex

        // Did either move?
        if ((flags1 | flags2) & B3_MOVED_NODE) == 0 {
            pair -= 2
            continue
        }

        // Is the node internal and moved?
        let refit1 = (flags1 & (B3_LEAF_NODE | B3_MOVED_NODE)) == B3_MOVED_NODE
        let refit2 = (flags2 & (B3_LEAF_NODE | B3_MOVED_NODE)) == B3_MOVED_NODE

        // If the node needs a refit then get the child index. Otherwise use a valid dummy index.
        // The store function won't actually modify the node at the dummy index. This
        // avoids an unpredictable branch. SIMD FTW.
        let children1 = refit1 ? Int(flags1 & B3_NODE_INDEX_MASK) : pair
        let children2 = refit2 ? Int(flags2 & B3_NODE_INDEX_MASK) : pair

        // Conditionally store the union.
        b3StoreAABBV(&node[0].aabb, b3UnionPairV(nodes + children1), refit1)
        b3StoreAABBV(&node[1].aabb, b3UnionPairV(nodes + children2), refit2)

        pair -= 2
    }
}

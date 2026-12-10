//
//  BroadPhase.swift
//  Physics3D
//
//  Box3D's broad_phase.c: the three proxy trees, and the pair search that
//  collides the dynamic tree with itself and with the static and kinematic
//  trees. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  `b3CrossContext` and `b3NodePair` are in BroadPhaseTypes.swift, as
//  `b3BroadPhase` points to the one. The other .c-local structs are here,
//  laid out as C's. C's fixed local arrays (the traversal stacks, the seed
//  queue) are temporary allocations of the same size; the candidate batch
//  and its scratch arrays are fixed arrays. Prefetching is a hint with no
//  effect on results: `b3PrefetchHash` and `b3Prefetch` are no-ops.
//
//  The tasks run inline, one worker. C's `b3StageParallelFor` stages its
//  tasks in the step's batch for the scheduler; here they run at once
//  (ParallelFor.swift's `b3RunParallelFor`), which gives the same pairs in
//  the same order: the work of a stage reads and writes nothing another
//  task of its batch touches. `b3EndPairs` stages the tree rebuild as a
//  deferred task (`b3StageDeferredTask`) that Box3D runs alongside the
//  narrow phase and joins before the solver's finalize; here it runs at
//  once, before the contacts are created, which read no tree.
//

func b3CreateBroadPhase(_ bp: inout b3BroadPhase, _ capacity: b3Capacity) {
    // _Static_assert( b3_bodyTypeCount == 3, "must be three body types" )

    bp.pairSet = b3CreateSet(b3MaxInt(32, 2 * capacity.contactCount))

    let staticCapacity = b3MaxInt(16, capacity.staticShapeCount)
    bp.trees[Int(b3_staticBody.rawValue)] = b3DynamicTree_Create(staticCapacity)

    let kinematicCapacity: Int32 = 16
    bp.trees[Int(b3_kinematicBody.rawValue)] = b3DynamicTree_Create(kinematicCapacity)

    let dynamicCapacity = b3MaxInt(16, capacity.dynamicShapeCount)
    bp.trees[Int(b3_dynamicBody.rawValue)] = b3DynamicTree_Create(dynamicCapacity)

    bp.movedSiblings = nil
    bp.crossContext = nil
}

func b3DestroyBroadPhase(_ bp: inout b3BroadPhase) {
    for i in 0 ..< Int(b3_bodyTypeCount.rawValue) {
        b3DynamicTree_Destroy(&bp.trees[i])
    }

    b3DestroySet(&bp.pairSet)

    bp = b3BroadPhase()
}

func b3BroadPhase_CreateProxy(
    _ bp: inout b3BroadPhase, _ proxyType: b3BodyType, _ aabb: b3AABB, _ categoryBits: UInt64, _ shapeIndex: Int32,
    _ forcePairCreation: Bool
) -> Int32 {
    B3_ASSERT(proxyType.rawValue < b3_bodyTypeCount.rawValue)

    let mark = (proxyType != b3_staticBody || forcePairCreation)

    let proxyId = b3CreateTreeProxyInternal(
        &bp.trees[Int(proxyType.rawValue)], aabb, categoryBits, UInt64(bitPattern: Int64(shapeIndex)), mark
    )
    let proxyKey = B3_PROXY_KEY(proxyId, proxyType)
    return proxyKey
}

func b3BroadPhase_DestroyProxy(_ bp: inout b3BroadPhase, _ proxyKey: Int32) {
    let proxyType = B3_PROXY_TYPE(proxyKey)
    let proxyId = B3_PROXY_ID(proxyKey)

    B3_ASSERT(proxyType.rawValue < b3_bodyTypeCount.rawValue)
    b3DynamicTree_DestroyProxy(&bp.trees[Int(proxyType.rawValue)], proxyId)
}

func b3BroadPhase_MoveProxy(_ bp: inout b3BroadPhase, _ proxyKey: Int32, _ aabb: b3AABB) {
    let proxyType = B3_PROXY_TYPE(proxyKey)
    let proxyId = B3_PROXY_ID(proxyKey)

    let mark = true
    b3DynamicTree_MoveProxyInternal(&bp.trees[Int(proxyType.rawValue)], proxyId, aabb, mark)
}

// Gather the sibling pairs with a moved node. This is done serially, it is cache friendly.
private func b3GatherMovedSiblings(_ tree: b3DynamicTree, _ pairIndices: UnsafeMutablePointer<Int32>) -> Int32 {
    let nodes = tree.nodes!
    let nodeEnd = tree.nodeEnd

    var count: Int32 = 0

    // Skip the root.
    var pair: Int32 = 2
    while pair < nodeEnd {
        // Push when either sibling moved.
        if ((nodes[Int(pair)].flagIndex | nodes[Int(pair) + 1].flagIndex) & B3_MOVED_NODE) != 0 {
            pairIndices[Int(count)] = pair
            count += 1
        }
        pair += 2
    }

    return count
}

let B3_CANDIDATE_BATCH: Int32 = 32

struct b3CandidatePair {
    var shapeIdA: Int32 = 0
    var shapeIdB: Int32 = 0
}

struct b3PairContext {
    var world: UnsafeMutablePointer<b3World>? = nil
    var pairKeys: UnsafeMutablePointer<b3Array<UInt64>>? = nil
    var batch = FixedArray32(repeating: b3CandidatePair())
    var batchCount: Int32 = 0

    // Compound shapes are static only, so only the static cross pass can meet one. Elsewhere
    // this stays false and the batch never reads a shape type.
    var checkCompounds: Bool = false

    /// C's tail padding, so the size is C's.
    private var tailPadding: (UInt8, UInt8, UInt8) = (0, 0, 0)
}

struct b3IndexPair {
    var a: Int32 = 0
    var b: Int32 = 0
}

/// A prefetch only warms the cache, so it's a no-op here.
@inline(__always)
private func b3PrefetchHash(_ set: UnsafeMutablePointer<b3HashSet>, _ hash: UInt32) {}

// The shape pair gauntlet. Everything here is a property of the pair, not of a compound child,
// so a compound runs it once for the whole pair.
private func b3ShouldCreatePair(_ world: UnsafeMutablePointer<b3World>, _ shapeIdA: Int32, _ shapeIdB: Int32) -> Bool {
    let shapeA = b3Array_Get(world.pointee.shapes, shapeIdA)
    let shapeB = b3Array_Get(world.pointee.shapes, shapeIdB)

    let bodyIdA = shapeA.pointee.bodyId
    let bodyIdB = shapeB.pointee.bodyId

    // Are the shapes on the same body?
    if bodyIdA == bodyIdB {
        return false
    }

    // Sensors are handled elsewhere
    if shapeA.pointee.sensorIndex != B3_NULL_INDEX || shapeB.pointee.sensorIndex != B3_NULL_INDEX {
        return false
    }

    if b3ShouldShapesCollide(shapeA.pointee.filter, shapeB.pointee.filter) == false {
        return false
    }

    // Does a joint override collision?
    let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)
    if b3ShouldBodiesCollide(world, bodyA, bodyB) == false {
        return false
    }

    // Custom user filter
    if (UInt32(shapeA.pointee.flags) & b3_enableCustomFiltering.rawValue) != 0
        || (UInt32(shapeB.pointee.flags) & b3_enableCustomFiltering.rawValue) != 0
    {
        if let customFilterFcn = world.pointee.customFilterFcn {
            let idA = b3ShapeId(index1: shapeIdA + 1, world0: world.pointee.worldId, generation: shapeA.pointee.generation)
            let idB = b3ShapeId(index1: shapeIdB + 1, world0: world.pointee.worldId, generation: shapeB.pointee.generation)
            if customFilterFcn(idA, idB, world.pointee.customFilterContext) == false {
                return false
            }
        }
    }

    return true
}

struct b3CompoundPairContext {
    var pairContext: UnsafeMutablePointer<b3PairContext>? = nil
    var pairSet: UnsafeMutablePointer<b3HashSet>? = nil
    var compoundShapeId: Int32 = 0
    var otherShapeId: Int32 = 0
}

private func b3CompoundChildCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    // B3_UNUSED( proxyId )

    let compoundContext = context!.assumingMemoryBound(to: b3CompoundPairContext.self)
    let childIndex = Int32(truncatingIfNeeded: userData)

    let key = b3ShapePairKey(compoundContext.pointee.compoundShapeId, compoundContext.pointee.otherShapeId, childIndex)
    if b3ContainsKey(compoundContext.pointee.pairSet!.pointee, key) == false {
        b3Array_Push(&compoundContext.pointee.pairContext!.pointee.pairKeys!.pointee, key)
    }

    return true
}

// One of the two shapes is a compound, so the pair becomes one pair per overlapping child. The
// child boxes live in the compound frame, so the other shape's box has to be demoted and pulled
// into that frame first.
private func b3EmitCompoundPairs(_ context: UnsafeMutablePointer<b3PairContext>, _ compoundShapeId: Int32, _ otherShapeId: Int32) {
    let world = context.pointee.world!

    let compoundShape = b3Array_Get(world.pointee.shapes, compoundShapeId)
    let otherShape = b3Array_Get(world.pointee.shapes, otherShapeId)

    let otherProxyKey = otherShape.pointee.proxyKey
    B3_ASSERT(otherProxyKey != B3_NULL_INDEX)
    let otherAABB = b3DynamicTree_GetAABB(
        world.pointee.broadPhase.trees[Int(B3_PROXY_TYPE(otherProxyKey).rawValue)], B3_PROXY_ID(otherProxyKey)
    )

    // Query bounds are float world space, so the demoted transform is the matching float frame
    let compoundTransform = b3ToRelativeTransform(b3GetBodyTransform(world, compoundShape.pointee.bodyId), b3Pos_zero)
    let localAABB = b3AABB_Transform(b3InvertTransform(compoundTransform), otherAABB)

    var compoundContext = b3CompoundPairContext(
        pairContext: context,
        pairSet: b3Address(of: &world.pointee.broadPhase.pairSet),
        compoundShapeId: compoundShapeId,
        otherShapeId: otherShapeId
    )

    let startCount = context.pointee.pairKeys!.pointee.count

    let view = b3GetCompoundTreeView(compoundShape.pointee.compound!)
    withUnsafeMutablePointer(to: &compoundContext) { compoundContext in
        let rawContext = UnsafeMutableRawPointer(compoundContext)
        _ = b3TreeView_Query(view, localAABB, B3_DEFAULT_MASK_BITS, false) { proxyId, userData in
            b3CompoundChildCallback(proxyId, userData, rawContext)
        }
    }

    if context.pointee.pairKeys!.pointee.count > startCount && b3ShouldCreatePair(world, compoundShapeId, otherShapeId) == false {
        b3Array_Resize(&context.pointee.pairKeys!.pointee, startCount)
    }
}

private func b3FlushCandidatePairs(_ context: UnsafeMutablePointer<b3PairContext>) {
    let world = context.pointee.world!
    let bp = b3Address(of: &world.pointee.broadPhase)

    let count1 = context.pointee.batchCount
    context.pointee.batchCount = 0

    var plain = FixedArray32(repeating: b3CandidatePair())
    var plainCount: Int32 = 0

    if context.pointee.checkCompounds {
        // A compound expands into one pair per child, so its key is not known yet and it cannot
        // ride the batched cull below.
        let shapes = world.pointee.shapes.data!
        for i in 0 ..< Int(count1) {
            let candidate = context.pointee.batch[i]
            let compoundA = shapes[Int(candidate.shapeIdA)].type == b3_compoundShape
            let compoundB = shapes[Int(candidate.shapeIdB)].type == b3_compoundShape

            if compoundA {
                // Compound versus compound is not supported
                B3_ASSERT(compoundB == false)
                b3EmitCompoundPairs(context, candidate.shapeIdA, candidate.shapeIdB)
            } else if compoundB {
                b3EmitCompoundPairs(context, candidate.shapeIdB, candidate.shapeIdA)
            } else {
                plain[Int(plainCount)] = candidate
                plainCount += 1
            }
        }
    } else {
        for i in 0 ..< Int(count1) {
            plain[i] = context.pointee.batch[i]
        }
        plainCount = count1
    }

    // Prefetch hash set entries. Less than 1% gain in Box2D but the 3D shape is fatter.
    var keys = FixedArray32<UInt64>(repeating: 0)
    var hashes = FixedArray32<UInt32>(repeating: 0)
    for i in 0 ..< Int(plainCount) {
        keys[i] = b3ShapePairKey(plain[i].shapeIdA, plain[i].shapeIdB, 0)
        hashes[i] = b3KeyHash(keys[i])
        b3PrefetchHash(b3Address(of: &bp.pointee.pairSet), hashes[i])
    }

    // Cull existing pairs.
    var candidates = FixedArray32(repeating: b3CandidatePair())
    var count2: Int32 = 0
    for i in 0 ..< Int(plainCount) {
        if b3ContainsHashedKey(bp.pointee.pairSet, keys[i], hashes[i]) == false {
            candidates[Int(count2)] = plain[i]
            keys[Int(count2)] = keys[i]
            count2 += 1
        }
    }

    // Prefetch shapes. (A no-op here.)

    // Filter candidates.
    for i in 0 ..< Int(count2) {
        if b3ShouldCreatePair(world, candidates[i].shapeIdA, candidates[i].shapeIdB) {
            // The pair passed the gauntlet. A new contact will be created.
            b3Array_Push(&context.pointee.pairKeys!.pointee, keys[i])
        }
    }
}

@inline(__always)
private func b3AddCandidatePair(_ shapeIdA: Int32, _ shapeIdB: Int32, _ context: UnsafeMutablePointer<b3PairContext>) {
    // Follow shape index order.
    let batchCount = Int(context.pointee.batchCount)
    context.pointee.batch[batchCount] = b3CandidatePair(shapeIdA: b3MinInt(shapeIdA, shapeIdB), shapeIdB: b3MaxInt(shapeIdA, shapeIdB))
    context.pointee.batchCount += 1
    if context.pointee.batchCount == B3_CANDIDATE_BATCH {
        b3FlushCandidatePairs(context)
    }
}

// Did either move and if so do they overlap?
@inline(__always)
private func b3TestPair(_ a: UnsafePointer<b3TreeNode>, _ b: UnsafePointer<b3TreeNode>) -> Bool {
    if ((a.pointee.flagIndex | b.pointee.flagIndex) & B3_MOVED_NODE) == 0 {
        return false
    }

    return b3OverlapV(a.pointee.aabb, b.pointee.aabb)
}

private func b3CollideProxyAndSubtree(
    _ proxy: UnsafePointer<b3TreeNode>, _ nodes: UnsafePointer<b3TreeNode>, _ pair: Int32, _ context: UnsafeMutablePointer<b3PairContext>
) {
    let proxyMark = proxy.pointee.flagIndex & B3_MOVED_NODE
    let boxv = b3LoadAABBV(proxy.pointee.aabb)
    let shapeId = proxy.pointee.shapeIndex

    withUnsafeTemporaryAllocation(of: Int32.self, capacity: Int(B3_TREE_STACK_SIZE)) { stackBuffer in
        let stack = stackBuffer.baseAddress!
        var stackCount: Int32 = 0
        stack[Int(stackCount)] = pair
        stackCount += 1

        while stackCount > 0 {
            stackCount -= 1
            let pair = stack[Int(stackCount)]
            for i in 0 ..< 2 {
                let node = nodes + Int(pair) + i
                if ((node.pointee.flagIndex | proxyMark) & B3_MOVED_NODE) == 0 {
                    continue
                }

                if b3OverlapNode(boxv, node) == false {
                    continue
                }

                if b3IsLeaf(node.pointee) {
                    b3AddCandidatePair(shapeId, node.pointee.shapeIndex, context)
                } else {
                    if stackCount < B3_TREE_STACK_SIZE {
                        stack[Int(stackCount)] = b3GetLeftChild(node.pointee)
                        stackCount += 1
                    } else {
                        B3_ASSERT(stackCount < B3_TREE_STACK_SIZE)
                    }
                }
            }
        }
    }
}

// Helper for b3CollideCrossPairs to avoid code duplication.
@inline(__always)
private func b3VisitPair(
    _ arrayA: UnsafePointer<b3TreeNode>, _ arrayB: UnsafePointer<b3TreeNode>, _ nodeA: UnsafePointer<b3TreeNode>,
    _ nodeB: UnsafePointer<b3TreeNode>, _ stack: UnsafeMutablePointer<b3IndexPair>, _ stackCount: inout Int32,
    _ context: UnsafeMutablePointer<b3PairContext>
) {
    if b3TestPair(nodeA, nodeB) == false {
        return
    }

    let leafA = b3IsLeaf(nodeA.pointee)
    let leafB = b3IsLeaf(nodeB.pointee)
    if leafA && leafB {
        b3AddCandidatePair(nodeA.pointee.shapeIndex, nodeB.pointee.shapeIndex, context)
    } else if leafA {
        b3CollideProxyAndSubtree(nodeA, arrayB, b3GetLeftChild(nodeB.pointee), context)
    } else if leafB {
        b3CollideProxyAndSubtree(nodeB, arrayA, b3GetLeftChild(nodeA.pointee), context)
    } else {
        if stackCount < B3_TREE_STACK_SIZE {
            stack[Int(stackCount)] = b3IndexPair(a: b3GetLeftChild(nodeA.pointee), b: b3GetLeftChild(nodeB.pointee))
            stackCount += 1
        } else {
            B3_ASSERT(stackCount < B3_TREE_STACK_SIZE)
        }
    }
}

// This collides two sub-trees against each other. They can live in the same dynamic tree.
// This can only generate pairs cross sub-tree, but not within a sub-tree. This fact means
// this does not generate duplicate pairs.
// For example consider the full binary tree A (B (D  E) C (F G))
// Colliding children of A (B and C) can give pairs (D,F) (D,G) (E,F) and (E,G).
// Then colliding children of B can give the pair (D,E) and for C (F,G).
// So no duplicates even when used for self-collision.
// Whenever a proxy is moved, the flag is propagated up the hierarchy to the root. So
// self collision gathers all those moved internal nodes and collides their subtrees together.
// See Real-time collision detection section 6.3.2. This is faster than querying every moved
// proxy against the whole tree. Scaling is linear instead of linear * log.
// Many other physics engines do this (Bepu, Rapier, etc). So nothing new here.
private func b3CollideCrossPairs(
    _ arrayA: UnsafePointer<b3TreeNode>, _ arrayB: UnsafePointer<b3TreeNode>, _ subtreeA: UnsafePointer<b3TreeNode>,
    _ subtreeB: UnsafePointer<b3TreeNode>, _ context: UnsafeMutablePointer<b3PairContext>
) {
    withUnsafeTemporaryAllocation(of: b3IndexPair.self, capacity: Int(B3_TREE_STACK_SIZE)) { stackBuffer in
        let stack = stackBuffer.baseAddress!
        var stackCount: Int32 = 0

        // Seed the stack.
        b3VisitPair(arrayA, arrayB, subtreeA, subtreeB, stack, &stackCount, context)

        while stackCount > 0 {
            stackCount -= 1
            let pair = stack[Int(stackCount)]
            for i in 0 ..< 2 {
                for j in 0 ..< 2 {
                    b3VisitPair(arrayA, arrayB, arrayA + Int(pair.a) + i, arrayB + Int(pair.b) + j, stack, &stackCount, context)
                }
            }
        }
    }
}

/// C's `&world->taskContexts.data[workerIndex].pairKeys`.
@inline(__always)
private func b3GetPairKeys(_ world: UnsafeMutablePointer<b3World>, _ workerIndex: Int32) -> UnsafeMutablePointer<b3Array<UInt64>> {
    b3Address(of: &world.pointee.taskContexts.data![Int(workerIndex)].pairKeys)
}

// This takes moved internal nodes and collides their sub-trees against each other.
private func b3SelfPairsTask(_ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?) {
    let world = context!.assumingMemoryBound(to: b3World.self)
    let bp = b3Address(of: &world.pointee.broadPhase)
    let tree = bp.pointee.trees[Int(b3_dynamicBody.rawValue)]
    let nodes = UnsafePointer(tree.nodes!)
    let siblingIndices = bp.pointee.movedSiblings!

    var pairContext = b3PairContext()
    pairContext.world = world
    pairContext.pairKeys = b3GetPairKeys(world, workerIndex)

    withUnsafeMutablePointer(to: &pairContext) { pairContext in
        for i in startIndex ..< endIndex {
            let nodeIndex = Int(siblingIndices[Int(i)])
            b3CollideCrossPairs(nodes, nodes, nodes + nodeIndex, nodes + nodeIndex + 1, pairContext)
        }

        b3FlushCandidatePairs(pairContext)
    }
}

// B3_CROSS_SEED_COUNT is in BroadPhaseTypes.swift.
// _Static_assert( ( B3_CROSS_SEED_COUNT & ( B3_CROSS_SEED_COUNT - 1 ) ) == 0, "must be power of 2" )

// This does a serial cross-tree breadth first search until the queue is full. Then it returns
// the queue pairs as seeds for a parallel search.
private func b3GatherCrossSeeds(_ treeA: b3DynamicTree, _ treeB: b3DynamicTree, _ seeds: UnsafeMutablePointer<b3NodePair>) -> Int32 {
    let nodesA = UnsafePointer(treeA.nodes!)
    let nodesB = UnsafePointer(treeB.nodes!)

    // Breadth-first search from the two roots as one pair. An empty tree has a sentinel root that
    // survives nothing.
    return withUnsafeTemporaryAllocation(of: b3NodePair.self, capacity: 2 * Int(B3_CROSS_SEED_COUNT)) { queueBuffer in
        let queue = queueBuffer.baseAddress!
        let mask = 2 * B3_CROSS_SEED_COUNT - 1
        var head: Int32 = 0
        var tail: Int32 = 0

        let rootA = nodesA + Int(B3_ROOT_NODE)
        let rootB = nodesB + Int(B3_ROOT_NODE)
        if b3TestPair(rootA, rootB) {
            queue[Int(tail & mask)] = b3NodePair(a: rootA.pointee, b: rootB.pointee)
            tail += 1
        }

        var seedCount: Int32 = 0
        while head < tail && seedCount + (tail - head) + 3 < B3_CROSS_SEED_COUNT {
            let pair = queue[Int(head & mask)]
            head += 1

            if b3IsLeaf(pair.a) || b3IsLeaf(pair.b) {
                seeds[Int(seedCount)] = pair
                seedCount += 1
                continue
            }

            let a = nodesA + Int(b3GetLeftChild(pair.a))
            let b = nodesB + Int(b3GetLeftChild(pair.b))

            // Nodes have two children each, so four combinations.
            for i in 0 ..< 2 {
                for j in 0 ..< 2 {
                    if b3TestPair(a + i, b + j) {
                        queue[Int(tail & mask)] = b3NodePair(a: a[i], b: b[j])
                        tail += 1
                    }
                }
            }
        }

        while head < tail {
            seeds[Int(seedCount)] = queue[Int(head & mask)]
            seedCount += 1
            head += 1
        }

        return seedCount
    }
}

/// C's `crossContext->seeds`, the array as a pointer to its first seed.
@inline(__always)
private func b3GetCrossSeeds(_ crossContext: UnsafeMutablePointer<b3CrossContext>) -> UnsafeMutablePointer<b3NodePair> {
    UnsafeMutableRawPointer(b3Address(of: &crossContext.pointee.seeds.storage)).assumingMemoryBound(to: b3NodePair.self)
}

private func b3CrossPairsTask(_ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?) {
    let crossContext = context!.assumingMemoryBound(to: b3CrossContext.self)
    let world = crossContext.pointee.world!
    let bp = b3Address(of: &world.pointee.broadPhase)
    let staticNodes = UnsafePointer(bp.pointee.trees[Int(b3_staticBody.rawValue)].nodes!)
    let kinematicNodes = UnsafePointer(bp.pointee.trees[Int(b3_kinematicBody.rawValue)].nodes!)
    let dynamicNodes = UnsafePointer(bp.pointee.trees[Int(b3_dynamicBody.rawValue)].nodes!)
    let seeds = b3GetCrossSeeds(crossContext)

    var pairContext = b3PairContext()
    pairContext.world = world
    pairContext.pairKeys = b3GetPairKeys(world, workerIndex)

    withUnsafeMutablePointer(to: &pairContext) { pairContext in
        // Static seeds come first, so the two passes are contiguous sub-ranges. The batch is drained
        // between them because only the static pass can meet a compound.
        let staticEnd = b3MinInt(endIndex, crossContext.pointee.staticSeedCount)

        pairContext.pointee.checkCompounds = crossContext.pointee.checkCompounds
        var i = startIndex
        while i < staticEnd {
            var seed = seeds[Int(i)]
            withUnsafePointer(to: &seed.a) { seedA in
                withUnsafePointer(to: &seed.b) { seedB in
                    b3CollideCrossPairs(dynamicNodes, staticNodes, seedA, seedB, pairContext)
                }
            }
            i += 1
        }
        b3FlushCandidatePairs(pairContext)

        pairContext.pointee.checkCompounds = false
        i = b3MaxInt(startIndex, crossContext.pointee.staticSeedCount)
        while i < endIndex {
            var seed = seeds[Int(i)]
            withUnsafePointer(to: &seed.a) { seedA in
                withUnsafePointer(to: &seed.b) { seedB in
                    b3CollideCrossPairs(dynamicNodes, kinematicNodes, seedA, seedB, pairContext)
                }
            }
            i += 1
        }
        b3FlushCandidatePairs(pairContext)
    }
}

private func b3UpdateTreesTask(_ context: UnsafeMutableRawPointer?) {
    let world = context!.assumingMemoryBound(to: b3World.self)
    _ = b3DynamicTree_Rebuild(&world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)], false)
    _ = b3DynamicTree_Rebuild(&world.pointee.broadPhase.trees[Int(b3_kinematicBody.rawValue)], false)
}

/// C's `b3StageParallelFor( world, type, callback, itemCount, minRange, context )`, its tasks run
/// at once (see the file comment), with the step context's parallel-for storage.
private func b3RunStagedParallelFor(
    _ world: UnsafeMutablePointer<b3World>, _ type: b3TaskType, _ callback: b3ParallelForCallback, _ itemCount: Int32,
    _ minRange: Int32, _ context: UnsafeMutableRawPointer?
) {
    let stepContext = world.pointee.stepContext!
    let tasks = UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.parallelForTasks.storage))
        .assumingMemoryBound(to: b3ParallelForTask.self)
    b3RunParallelFor(
        b3Address(of: &stepContext.pointee.parallelFor), tasks, world.pointee.workerCount, callback, itemCount, minRange, context
    )
}

func b3BeginPairs(_ world: UnsafeMutablePointer<b3World>) -> Bool {
    let bp = b3Address(of: &world.pointee.broadPhase)

    var needUpdate = b3HasTreeMoved(bp.pointee.trees[Int(b3_staticBody.rawValue)])
    needUpdate = needUpdate || b3NeedsRebuild(bp.pointee.trees[Int(b3_kinematicBody.rawValue)])
    needUpdate = needUpdate || b3NeedsRebuild(bp.pointee.trees[Int(b3_dynamicBody.rawValue)])

    if needUpdate == false {
        return false
    }

    let alloc = b3Address(of: &world.pointee.stack)

    for i in 0 ..< Int(world.pointee.workerCount) {
        b3Array_Clear(&world.pointee.taskContexts.data![i].pairKeys)
    }

    // Generate pairs by querying the dynamic body tree against itself and against
    // the kinematic and static trees.
    do {
        // Get the sibling pairs of the dynamic body tree that have moved.
        let dynamicTree = bp.pointee.trees[Int(b3_dynamicBody.rawValue)]
        let pairCapacity = b3MaxInt(dynamicTree.nodeEnd / 2, 1)
        bp.pointee.movedSiblings = b3StackAlloc(&alloc.pointee, pairCapacity, Int32.self, "moved pairs")
        let dynamicMoveCount = b3GatherMovedSiblings(dynamicTree, bp.pointee.movedSiblings!)

        let crossContext = b3StackAlloc(&alloc.pointee, 1, b3CrossContext.self, "cross context")!
        bp.pointee.crossContext = crossContext

        // Get seeds for colliding against the static and kinematic trees.
        let seeds = b3GetCrossSeeds(crossContext)
        let staticSeedCount = b3GatherCrossSeeds(dynamicTree, bp.pointee.trees[Int(b3_staticBody.rawValue)], seeds)
        B3_ASSERT(staticSeedCount <= B3_CROSS_SEED_COUNT)
        let kinematicSeedCount = b3GatherCrossSeeds(
            dynamicTree, bp.pointee.trees[Int(b3_kinematicBody.rawValue)], seeds + Int(staticSeedCount)
        )
        B3_ASSERT(kinematicSeedCount <= B3_CROSS_SEED_COUNT)

        crossContext.pointee.world = world
        crossContext.pointee.staticSeedCount = staticSeedCount
        crossContext.pointee.crossMoveCount = staticSeedCount + kinematicSeedCount
        crossContext.pointee.dynamicMoveCount = dynamicMoveCount
        crossContext.pointee.checkCompounds = world.pointee.compoundShapeCount > 0

        // Collide the dynamic body tree against the static and kinematic trees.
        b3RunStagedParallelFor(
            world, b3_taskPairs, b3CrossPairsTask, crossContext.pointee.crossMoveCount, 1, UnsafeMutableRawPointer(crossContext)
        )
    }

    return true
}

func b3StageSelfPairs(_ world: UnsafeMutablePointer<b3World>) {
    // Collide the dynamic body tree against itself.
    b3RunStagedParallelFor(
        world, b3_taskPairs, b3SelfPairsTask, world.pointee.broadPhase.crossContext!.pointee.dynamicMoveCount, 64,
        UnsafeMutableRawPointer(world)
    )
}

func b3EndPairs(_ world: UnsafeMutablePointer<b3World>) {
    let bp = b3Address(of: &world.pointee.broadPhase)
    let alloc = b3Address(of: &world.pointee.stack)

    b3StackFree(&alloc.pointee, bp.pointee.crossContext)
    bp.pointee.crossContext = nil

    b3DynamicTree_ClearMoved(&bp.pointee.trees[Int(b3_staticBody.rawValue)])

    // Update stale trees.
    // C: b3StageDeferredTask( world->stepContext, b3_taskTreeRebuild, &b3UpdateTreesTask, world ), run at once.
    b3UpdateTreesTask(UnsafeMutableRawPointer(world))

    // Pairs arrive in deterministic order but scrambled relative to body and shape order.
    // Sorting them here improves solver performance and makes contact order independent of
    // tree structure.
    var pairCount: Int32 = 0
    for i in 0 ..< Int(world.pointee.workerCount) {
        pairCount += world.pointee.taskContexts.data![i].pairKeys.count
    }

    let pairKeys = b3StackAlloc(&alloc.pointee, b3MaxInt(pairCount, 1), UInt64.self, "pair keys")!
    var keyCount: Int32 = 0
    for i in 0 ..< Int(world.pointee.workerCount) {
        let workerKeys = world.pointee.taskContexts.data![i].pairKeys
        if workerKeys.count > 0 {
            (pairKeys + Int(keyCount)).update(from: workerKeys.data!, count: Int(workerKeys.count))
            keyCount += workerKeys.count
        }
    }

    B3_ASSERT(keyCount == pairCount)

    QSORT(
        Int(pairCount),
        { i, j in pairKeys[i] < pairKeys[j] },
        { i, j in
            let tmp = pairKeys[i]
            pairKeys[i] = pairKeys[j]
            pairKeys[j] = tmp
        }
    )

    for i in 0 ..< Int(keyCount) {
        let key = pairKeys[i]

        // The traversal is cross subtree and the seeds are disjoint, so a duplicate key means a
        // real bug. Trap it in a validation build, and skip rather than double add to the pair
        // set, which a later destroy would then remove once.
        let duplicate = i > 0 && key == pairKeys[i - 1]
        // B3_VALIDATE( duplicate == false )
        if duplicate {
            continue
        }

        let shapeIdA = Int32(truncatingIfNeeded: (key >> UInt64(64 - B3_SHAPE_POWER)) & UInt64(B3_SHAPE_MASK))
        let shapeIdB = Int32(truncatingIfNeeded: (key >> UInt64(64 - 2 * B3_SHAPE_POWER)) & UInt64(B3_SHAPE_MASK))
        let childIndex = Int32(truncatingIfNeeded: key & UInt64(B3_CHILD_MASK))

        let shapeA = b3Array_Get(world.pointee.shapes, shapeIdA)
        let shapeB = b3Array_Get(world.pointee.shapes, shapeIdB)

        b3CreateContact(world, shapeA, shapeB, childIndex)
    }

    b3StackFree(&alloc.pointee, pairKeys)

    b3StackFree(&alloc.pointee, bp.pointee.movedSiblings)
    bp.pointee.movedSiblings = nil

    b3ValidateSolverSets(world)
}

func b3BroadPhase_TestOverlap(_ bp: b3BroadPhase, _ proxyKeyA: Int32, _ proxyKeyB: Int32) -> Bool {
    let typeIndexA = Int(B3_PROXY_TYPE(proxyKeyA).rawValue)
    let proxyIdA = B3_PROXY_ID(proxyKeyA)
    let typeIndexB = Int(B3_PROXY_TYPE(proxyKeyB).rawValue)
    let proxyIdB = B3_PROXY_ID(proxyKeyB)

    let aabbA = b3DynamicTree_GetAABB(bp.trees[typeIndexA], proxyIdA)
    let aabbB = b3DynamicTree_GetAABB(bp.trees[typeIndexB], proxyIdB)
    return b3AABB_Overlaps(aabbA, aabbB)
}

func b3BroadPhase_GetShapeIndex(_ bp: inout b3BroadPhase, _ proxyKey: Int32) -> Int32 {
    let typeIndex = Int(B3_PROXY_TYPE(proxyKey).rawValue)
    let proxyId = B3_PROXY_ID(proxyKey)

    return Int32(truncatingIfNeeded: b3DynamicTree_GetUserData(bp.trees[typeIndex], proxyId))
}

func b3ValidateBroadPhase(_ bp: b3BroadPhase) {
    b3DynamicTree_Validate(bp.trees[Int(b3_dynamicBody.rawValue)])
    b3DynamicTree_Validate(bp.trees[Int(b3_kinematicBody.rawValue)])

    // todo validate every shape AABB is contained in tree AABB
}

func b3ValidateNoMoved(_ bp: b3BroadPhase) {
    if B3_ENABLE_VALIDATION {
        for j in 0 ..< Int(b3_bodyTypeCount.rawValue) {
            let tree = bp.trees[j]
            b3DynamicTree_ValidateNoMoved(tree)
        }
    }
}

//
//  CollisionTypes.swift
//  Physics3D
//
//  The collision types of Box3D's types.h and collision.h, laid out as C
//  lays them out, field for field. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A C enum is a struct over its `UInt32` raw value, as Swift imports it,
//  with its cases as constants. A C array is a `FixedArray`. A pointer is an
//  optional unsafe pointer; types that hold one aren't `Sendable`.
//
//  The dynamic tree's callbacks take no `void* context`: a Swift closure
//  captures what it needs, as in Physics2D. The variable-size hull blob
//  (`b3HullData` and the arrays its byte offsets lead to) is read through
//  `UnsafePointer<b3HullData>`, as C reads it.
//

// MARK: Query

/// Low level ray cast input data.
public struct b3RayCastInput: Sendable {
    /// Start point of the ray cast.
    public var origin: b3Vec3
    /// Translation of the ray cast.
    /// end = start + translation.
    public var translation: b3Vec3
    /// The maximum fraction of the translation to consider, typically 1
    public var maxFraction: Float

    @inline(__always)
    public init(origin: b3Vec3 = b3Vec3(), translation: b3Vec3 = b3Vec3(), maxFraction: Float = 0) {
        self.origin = origin
        self.translation = translation
        self.maxFraction = maxFraction
    }
}

/// A shape proxy is used by the GJK algorithm. It can represent a convex shape.
public struct b3ShapeProxy {
    /// The point cloud.
    public var points: UnsafePointer<b3Vec3>?
    /// The number of points. Do not exceed B3_MAX_SHAPE_CAST_POINTS.
    public var count: Int32
    /// The external radius of the point cloud.
    public var radius: Float

    @inline(__always)
    public init(points: UnsafePointer<b3Vec3>? = nil, count: Int32 = 0, radius: Float = 0) {
        self.points = points
        self.count = count
        self.radius = radius
    }
}

/// Low level shape cast input in generic form. This allows casting an arbitrary point
/// cloud wrap with a radius. For example, a sphere is a single point with a non-zero radius.
/// A capsule is two points with a non-zero radius. A box is four points with a zero radius.
public struct b3ShapeCastInput {
    /// A generic query shape.
    public var proxy: b3ShapeProxy
    /// The translation of the shape cast.
    public var translation: b3Vec3
    /// The maximum fraction of the translation to consider, typically 1.
    public var maxFraction: Float
    /// Allow shape cast to encroach when initially touching. This only works if the radius is
    /// greater than zero.
    public var canEncroach: Bool

    @inline(__always)
    public init(proxy: b3ShapeProxy = b3ShapeProxy(), translation: b3Vec3 = b3Vec3(), maxFraction: Float = 0, canEncroach: Bool = false) {
        self.proxy = proxy
        self.translation = translation
        self.maxFraction = maxFraction
        self.canEncroach = canEncroach
    }
}

/// Input for sweeping an AABB through a dynamic tree. The box is in the tree's world float frame.
/// The caller folds the cast shape radius and any world origin into the box, so the tree traversal
/// stays a conservative box sweep and the precise narrow phase happens per shape in the callback.
public struct b3BoxCastInput: Sendable {
    /// The AABB to cast, in the tree's frame.
    public var box: b3AABB
    /// The sweep translation.
    public var translation: b3Vec3
    /// The maximum fraction of the translation to consider, typically 1.
    public var maxFraction: Float

    @inline(__always)
    public init(box: b3AABB = b3AABB(), translation: b3Vec3 = b3Vec3(), maxFraction: Float = 0) {
        self.box = box
        self.translation = translation
        self.maxFraction = maxFraction
    }
}

/// Low level ray cast or shape-cast output data.
public struct b3CastOutput: Sendable {
    /// The surface normal at the hit point.
    public var normal: b3Vec3
    /// The surface hit point.
    public var point: b3Vec3
    /// The fraction of the input translation at collision.
    public var fraction: Float
    /// The number of iterations used.
    public var iterations: Int32
    /// The index of the mesh or height field triangle hit.
    public var triangleIndex: Int32
    /// The index of the compound child shape.
    public var childIndex: Int32
    /// The material index. May be -1 for null.
    public var materialIndex: Int32
    /// Did the cast hit?
    public var hit: Bool

    @inline(__always)
    public init(normal: b3Vec3 = b3Vec3(), point: b3Vec3 = b3Vec3(), fraction: Float = 0, iterations: Int32 = 0, triangleIndex: Int32 = 0, childIndex: Int32 = 0, materialIndex: Int32 = 0, hit: Bool = false) {
        self.normal = normal
        self.point = point
        self.fraction = fraction
        self.iterations = iterations
        self.triangleIndex = triangleIndex
        self.childIndex = childIndex
        self.materialIndex = materialIndex
        self.hit = hit
    }
}

/// Same type in single precision.
public typealias b3WorldCastOutput = b3CastOutput

/// Used to warm start the GJK simplex. If you call this function multiple times with nearby
/// transforms this might improve performance. Otherwise you can zero initialize this.
/// The distance cache must be initialized to zero on the first call.
/// Users should generally just zero initialize this structure for each call.
public struct b3SimplexCache: Sendable {
    /// Value use to compare length, area, volume of two simplexes.
    public var metric: Float
    /// The number of stored simplex points
    public var count: UInt16
    /// The cached simplex indices on shape A
    public var indexA: FixedArray4<UInt8>
    /// The cached simplex indices on shape B
    public var indexB: FixedArray4<UInt8>

    @inline(__always)
    public init(metric: Float = 0, count: UInt16 = 0, indexA: FixedArray4<UInt8> = FixedArray4(repeating: 0), indexB: FixedArray4<UInt8> = FixedArray4(repeating: 0)) {
        self.metric = metric
        self.count = count
        self.indexA = indexA
        self.indexB = indexB
    }
}

public let b3_emptyDistanceCache = b3SimplexCache()

/// Input parameters for b3ShapeCast
public struct b3ShapeCastPairInput {
    /// The proxy for shape A
    public var proxyA: b3ShapeProxy
    /// The proxy for shape B
    public var proxyB: b3ShapeProxy
    /// Transform of shape B in shape A's frame, the relative pose B in A
    public var transform: b3Transform
    /// The translation of shape B, in A's frame
    public var translationB: b3Vec3
    /// The fraction of the translation to consider, typically 1
    public var maxFraction: Float
    /// Allows shapes with a radius to move slightly closer if already touching
    public var canEncroach: Bool

    @inline(__always)
    public init(proxyA: b3ShapeProxy = b3ShapeProxy(), proxyB: b3ShapeProxy = b3ShapeProxy(), transform: b3Transform = b3Transform(), translationB: b3Vec3 = b3Vec3(), maxFraction: Float = 0, canEncroach: Bool = false) {
        self.proxyA = proxyA
        self.proxyB = proxyB
        self.transform = transform
        self.translationB = translationB
        self.maxFraction = maxFraction
        self.canEncroach = canEncroach
    }
}

/// Input for b3ShapeDistance
public struct b3DistanceInput {
    /// The proxy for shape A
    public var proxyA: b3ShapeProxy
    /// The proxy for shape B
    public var proxyB: b3ShapeProxy
    /// Transform of shape B in shape A's frame, the relative pose B in A
    /// (b3InvMulWorldTransforms( worldA, worldB )). The query is origin independent and runs in
    /// frame A.
    public var transform: b3Transform
    /// Should the proxy radius be considered?
    public var useRadii: Bool

    @inline(__always)
    public init(proxyA: b3ShapeProxy = b3ShapeProxy(), proxyB: b3ShapeProxy = b3ShapeProxy(), transform: b3Transform = b3Transform(), useRadii: Bool = false) {
        self.proxyA = proxyA
        self.proxyB = proxyB
        self.transform = transform
        self.useRadii = useRadii
    }
}

/// Output for b3ShapeDistance
public struct b3DistanceOutput: Sendable {
    /// Closest point on shapeA, in shape A's frame
    public var pointA: b3Vec3
    /// Closest point on shapeB, in shape A's frame
    public var pointB: b3Vec3
    /// A to B normal in shape A's frame. Invalid if distance is zero.
    public var normal: b3Vec3
    /// The final distance, zero if overlapped
    public var distance: Float
    /// Number of GJK iterations used
    public var iterations: Int32
    /// The number of simplexes stored in the simplex array
    public var simplexCount: Int32

    @inline(__always)
    public init(pointA: b3Vec3 = b3Vec3(), pointB: b3Vec3 = b3Vec3(), normal: b3Vec3 = b3Vec3(), distance: Float = 0, iterations: Int32 = 0, simplexCount: Int32 = 0) {
        self.pointA = pointA
        self.pointB = pointB
        self.normal = normal
        self.distance = distance
        self.iterations = iterations
        self.simplexCount = simplexCount
    }
}

/// Simplex vertex for debugging the GJK algorithm
public struct b3SimplexVertex: Sendable {
    /// support point in proxyA
    public var wA: b3Vec3
    /// support point in proxyB
    public var wB: b3Vec3
    /// wB - wA
    public var w: b3Vec3
    /// barycentric coordinates
    public var a: Float
    /// wA index
    public var indexA: Int32
    /// wB index
    public var indexB: Int32

    @inline(__always)
    public init(wA: b3Vec3 = b3Vec3(), wB: b3Vec3 = b3Vec3(), w: b3Vec3 = b3Vec3(), a: Float = 0, indexA: Int32 = 0, indexB: Int32 = 0) {
        self.wA = wA
        self.wB = wB
        self.w = w
        self.a = a
        self.indexA = indexA
        self.indexB = indexB
    }
}

/// Simplex from the GJK algorithm
public struct b3Simplex: Sendable {
    /// vertices
    public var vertices: FixedArray4<b3SimplexVertex>
    /// number of valid vertices
    public var count: Int32

    @inline(__always)
    public init(vertices: FixedArray4<b3SimplexVertex> = FixedArray4(repeating: b3SimplexVertex()), count: Int32 = 0) {
        self.vertices = vertices
        self.count = count
    }
}

/// This describes the motion of a body/shape for TOI computation. Shapes are defined with respect
/// to the body origin, which may not coincide with the center of mass. However, to support dynamics
/// we must interpolate the center of mass position.
public struct b3Sweep: Sendable {
    /// Local center of mass position
    public var localCenter: b3Vec3
    /// Starting center of mass world position
    public var c1: b3Vec3
    /// Ending center of mass world position
    public var c2: b3Vec3
    /// Starting world rotation
    public var q1: b3Quat
    /// Ending world rotation
    public var q2: b3Quat

    @inline(__always)
    public init(localCenter: b3Vec3 = b3Vec3(), c1: b3Vec3 = b3Vec3(), c2: b3Vec3 = b3Vec3(), q1: b3Quat = b3Quat(), q2: b3Quat = b3Quat()) {
        self.localCenter = localCenter
        self.c1 = c1
        self.c2 = c2
        self.q1 = q1
        self.q2 = q2
    }
}

/// Time of impact input
public struct b3TOIInput {
    /// The proxy for shape A
    public var proxyA: b3ShapeProxy
    /// The proxy for shape B
    public var proxyB: b3ShapeProxy
    /// The movement of shape A
    public var sweepA: b3Sweep
    /// The movement of shape B
    public var sweepB: b3Sweep
    /// Defines the sweep interval [0, tMax]
    public var maxFraction: Float

    @inline(__always)
    public init(proxyA: b3ShapeProxy = b3ShapeProxy(), proxyB: b3ShapeProxy = b3ShapeProxy(), sweepA: b3Sweep = b3Sweep(), sweepB: b3Sweep = b3Sweep(), maxFraction: Float = 0) {
        self.proxyA = proxyA
        self.proxyB = proxyB
        self.sweepA = sweepA
        self.sweepB = sweepB
        self.maxFraction = maxFraction
    }
}

/// Describes the TOI output
public struct b3TOIState: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_toiStateUnknown = b3TOIState(rawValue: 0)
public let b3_toiStateFailed = b3TOIState(rawValue: 1)
public let b3_toiStateOverlapped = b3TOIState(rawValue: 2)
public let b3_toiStateHit = b3TOIState(rawValue: 3)
public let b3_toiStateSeparated = b3TOIState(rawValue: 4)

/// Time of impact output.
public struct b3TOIOutput: Sendable {
    /// The type of result.
    public var state: b3TOIState
    /// The hit point. A shared point if overlapped.
    public var point: b3Vec3
    /// The hit normal. Zero if overlapped.
    public var normal: b3Vec3
    /// The sweep time of the collision. 0 if overlapped.
    public var fraction: Float
    /// The final distance. 0 if overlapped.
    public var distance: Float
    /// Number of outer iterations.
    public var distanceIterations: Int32
    /// Total number of push back iterations.
    public var pushBackIterations: Int32
    /// Total number of root iterations.
    public var rootIterations: Int32
    /// Indicates that the time of impact detected initial
    /// overlap and used a fallback sphere as a last ditch effort
    /// to prevent tunneling.
    public var usedFallback: Bool

    @inline(__always)
    public init(state: b3TOIState = b3_toiStateUnknown, point: b3Vec3 = b3Vec3(), normal: b3Vec3 = b3Vec3(), fraction: Float = 0, distance: Float = 0, distanceIterations: Int32 = 0, pushBackIterations: Int32 = 0, rootIterations: Int32 = 0, usedFallback: Bool = false) {
        self.state = state
        self.point = point
        self.normal = normal
        self.fraction = fraction
        self.distance = distance
        self.distanceIterations = distanceIterations
        self.pushBackIterations = pushBackIterations
        self.rootIterations = rootIterations
        self.usedFallback = usedFallback
    }
}

// MARK: Dynamic tree

/// A node in the dynamic tree. Siblings sit together at an even index so two nodes fit in
/// a 64 byte cache line. The root is at index zero and index one always empty.
public struct b3TreeNode: Sendable {
    /// The node bounding box
    public var aabb: b3AABB
    /// bit 31 : 1 for leaf node
    /// bit 30 : 1 for moved flag
    /// bits 0-29 : index of the sibling pair node or the proxy id for a leaf
    public var flagIndex: UInt32
    /// The height of an internal node. A leaf has zero height.
    /// (C's union of `height` and `shapeIndex`.)
    public var height: Int32

    @inline(__always)
    public init(aabb: b3AABB = b3AABB(), flagIndex: UInt32 = 0, height: Int32 = 0) {
        self.aabb = aabb
        self.flagIndex = flagIndex
        self.height = height
    }

    /// The shape index for a leaf. Truncated from proxy user data.
    public var shapeIndex: Int32 {
        @inline(__always) get { height }
        @inline(__always) set { height = newValue }
    }
}

/// Separate storage for tree leaves.
public struct b3TreeProxy: Sendable {
    /// User data is an index instead of void* because it is used internally as a shape index.
    public var userData: UInt64
    /// Category bits for collision filtering.
    public var categoryBits: UInt64
    /// The leaf node. B3_NULL_INDEX for a free proxy.
    public var node: Int32
    /// Next free proxy.
    public var next: Int32

    @inline(__always)
    public init(userData: UInt64 = 0, categoryBits: UInt64 = 0, node: Int32 = 0, next: Int32 = 0) {
        self.userData = userData
        self.categoryBits = categoryBits
        self.node = node
        self.next = next
    }
}

/// Dynamic tree version for compatibility testing.
public let B3_DYNAMIC_TREE_VERSION: UInt64 = 0x1D6F_4C2A_73B8_0E91

/// The dynamic tree structure. This should be considered private data.
/// It is placed here for performance reasons.
public struct b3DynamicTree {
    /// The dynamic tree version. Always the first field. Useful
    /// if the tree is serialized.
    public var version: UInt64
    /// Array of nodes. The root is at index zero and index 1 is empty.
    /// Otherwise siblings are paired at even indices. Has holes for free node pairs.
    public var nodes: UnsafeMutablePointer<b3TreeNode>?
    /// Parent index per node. The free list is interweaved.
    public var parents: UnsafeMutablePointer<Int32>?
    /// Proxy data split from node array as cold data.
    public var proxies: UnsafeMutablePointer<b3TreeProxy>?
    /// Every allocated node has a lower index than this.
    public var nodeEnd: Int32
    /// The allocated node space
    public var nodeCapacity: Int32
    /// Free pairs below nodeEnd
    public var pairFreeList: Int32
    /// Number of proxies created
    public var proxyCount: Int32
    /// The allocated proxy space
    public var proxyCapacity: Int32
    /// Proxy free list
    public var proxyFreeList: Int32
    /// Array of nodes for rebuild.
    public var swapNodes: UnsafeMutablePointer<b3TreeNode>?
    /// Leaf indices for rebuild
    public var leafIndices: UnsafeMutablePointer<Int32>?
    /// Leaves for the rebuild. May represent a proxy or a retained subtree.
    public var leafNodes: UnsafeMutablePointer<b3TreeNode>?
    /// Leaf bounding boxes for rebuild
    public var leafBoxes: UnsafeMutablePointer<b3AABB>?
    /// Leaf bounding box centers for rebuild
    public var leafCenters: UnsafeMutablePointer<b3Vec3>?
    /// Bins for sorting during rebuild
    public var binIndices: UnsafeMutablePointer<Int32>?
    /// Allocated space for rebuilding
    public var rebuildCapacity: Int32
    /// Rebuild orders the nodes so the children follow parents. Cache friendly for queries
    /// and refitting. The order can be disrupted by proxy creation.
    public var dfsOrdered: Bool

    @inline(__always)
    public init(version: UInt64 = 0, nodes: UnsafeMutablePointer<b3TreeNode>? = nil, parents: UnsafeMutablePointer<Int32>? = nil, proxies: UnsafeMutablePointer<b3TreeProxy>? = nil, nodeEnd: Int32 = 0, nodeCapacity: Int32 = 0, pairFreeList: Int32 = 0, proxyCount: Int32 = 0, proxyCapacity: Int32 = 0, proxyFreeList: Int32 = 0, swapNodes: UnsafeMutablePointer<b3TreeNode>? = nil, leafIndices: UnsafeMutablePointer<Int32>? = nil, leafNodes: UnsafeMutablePointer<b3TreeNode>? = nil, leafBoxes: UnsafeMutablePointer<b3AABB>? = nil, leafCenters: UnsafeMutablePointer<b3Vec3>? = nil, binIndices: UnsafeMutablePointer<Int32>? = nil, rebuildCapacity: Int32 = 0, dfsOrdered: Bool = false) {
        self.version = version
        self.nodes = nodes
        self.parents = parents
        self.proxies = proxies
        self.nodeEnd = nodeEnd
        self.nodeCapacity = nodeCapacity
        self.pairFreeList = pairFreeList
        self.proxyCount = proxyCount
        self.proxyCapacity = proxyCapacity
        self.proxyFreeList = proxyFreeList
        self.swapNodes = swapNodes
        self.leafIndices = leafIndices
        self.leafNodes = leafNodes
        self.leafBoxes = leafBoxes
        self.leafCenters = leafCenters
        self.binIndices = binIndices
        self.rebuildCapacity = rebuildCapacity
        self.dfsOrdered = dfsOrdered
    }
}

/// These are performance results returned by dynamic tree queries.
public struct b3TreeStats: Sendable {
    /// Number of internal nodes visited during the query
    public var nodeVisits: Int32
    /// Number of leaf nodes visited during the query
    public var leafVisits: Int32

    @inline(__always)
    public init(nodeVisits: Int32 = 0, leafVisits: Int32 = 0) {
        self.nodeVisits = nodeVisits
        self.leafVisits = leafVisits
    }
}

/// This function receives proxies found in the AABB query.
/// @return true if the query should continue
public typealias b3TreeQueryCallbackFcn = (_ proxyId: Int32, _ userData: UInt64) -> Bool

/// This function receives the minimum distance squared so far and proxy to check in the closest
/// query.
/// @return minimum distance squared to user objects in the proxy
public typealias b3TreeQueryClosestCallbackFcn = (_ distanceSqrMin: Float, _ proxyId: Int32, _ userData: UInt64) -> Float

/// This function receives clipped AABB cast input for a proxy. The function returns the new cast
/// fraction.
/// - return a value of 0 to terminate the cast
/// - return a value less than input->maxFraction to clip the cast
/// - return a value of input->maxFraction to continue the cast without clipping
public typealias b3TreeBoxCastCallbackFcn = (_ input: b3BoxCastInput, _ proxyId: Int32, _ userData: UInt64) -> Float

/// This function receives clipped ray cast input for a proxy. The function
/// returns the new ray fraction.
/// - return a value of 0 to terminate the ray cast
/// - return a value less than input->maxFraction to clip the ray
/// - return a value of input->maxFraction to continue the ray cast without clipping
public typealias b3TreeRayCastCallbackFcn = (_ input: b3RayCastInput, _ proxyId: Int32, _ userData: UInt64) -> Float

/// Get proxy user data
@inline(__always)
public func b3DynamicTree_GetUserData(_ tree: b3DynamicTree, _ proxyId: Int32) -> UInt64 {
    tree.proxies![Int(proxyId)].userData
}

/// Get the AABB of a proxy
@inline(__always)
public func b3DynamicTree_GetAABB(_ tree: b3DynamicTree, _ proxyId: Int32) -> b3AABB {
    tree.nodes![Int(tree.proxies![Int(proxyId)].node)].aabb
}

// MARK: Character mover

/// The plane between a character mover and a shape
public struct b3PlaneResult: Sendable {
    /// Outward pointing plane.
    public var plane: b3Plane
    /// Closest point on the shape. May not be unique.
    public var point: b3Vec3
    /// The index of the mesh or height field triangle hit.
    public var triangleIndex: Int32
    /// The index of the compound child shape.
    public var childIndex: Int32
    /// The material index.
    public var materialIndex: Int32

    @inline(__always)
    public init(plane: b3Plane = b3Plane(), point: b3Vec3 = b3Vec3(), triangleIndex: Int32 = 0, childIndex: Int32 = 0, materialIndex: Int32 = 0) {
        self.plane = plane
        self.point = point
        self.triangleIndex = triangleIndex
        self.childIndex = childIndex
        self.materialIndex = materialIndex
    }
}

/// These are collision planes that can be fed to b3SolvePlanes. Normally
/// this is assembled by the user from plane results in b3PlaneResult.
public struct b3CollisionPlane: Sendable {
    /// The collision plane between the mover and some shape.
    public var plane: b3Plane
    /// Setting this to FLT_MAX makes the plane as rigid as possible. Lower values can
    /// make the plane collision soft. Usually in meters.
    public var pushLimit: Float
    /// The push on the mover determined by b3SolvePlanes. Usually in meters.
    public var push: Float
    /// Indicates if b3ClipVector should clip against this plane. Should be false for soft
    /// collision.
    public var clipVelocity: Bool

    @inline(__always)
    public init(plane: b3Plane = b3Plane(), pushLimit: Float = 0, push: Float = 0, clipVelocity: Bool = false) {
        self.plane = plane
        self.pushLimit = pushLimit
        self.push = push
        self.clipVelocity = clipVelocity
    }
}

/// Result returned by b3SolvePlanes.
public struct b3PlaneSolverResult: Sendable {
    /// The final relative translation.
    public var delta: b3Vec3
    /// The number of iterations used by the plane solver. For diagnostics.
    public var iterationCount: Int32

    @inline(__always)
    public init(delta: b3Vec3 = b3Vec3(), iterationCount: Int32 = 0) {
        self.delta = delta
        self.iterationCount = iterationCount
    }
}

// MARK: Geometry

/// This holds the mass data computed for a shape.
public struct b3MassData: Sendable {
    /// The shape mass
    public var mass: Float
    /// The local center of mass position.
    public var center: b3Vec3
    /// The inertia tensor about the shape center of mass.
    public var inertia: b3Matrix3

    @inline(__always)
    public init(mass: Float = 0, center: b3Vec3 = b3Vec3(), inertia: b3Matrix3 = b3Matrix3()) {
        self.mass = mass
        self.center = center
        self.inertia = inertia
    }
}

/// A solid sphere
public struct b3Sphere: Sendable {
    /// The local center
    public var center: b3Vec3
    /// The radius
    public var radius: Float

    @inline(__always)
    public init(center: b3Vec3 = b3Vec3(), radius: Float = 0) {
        self.center = center
        self.radius = radius
    }
}

/// A solid capsule can be viewed as two hemispheres connected by a cylinder.
public struct b3Capsule: Sendable {
    /// Local center of the first hemisphere
    public var center1: b3Vec3
    /// Local center of the second hemisphere
    public var center2: b3Vec3
    /// The radius of the hemispheres
    public var radius: Float

    @inline(__always)
    public init(center1: b3Vec3 = b3Vec3(), center2: b3Vec3 = b3Vec3(), radius: Float = 0) {
        self.center1 = center1
        self.center2 = center2
        self.radius = radius
    }
}

/// A hull vertex. Identified by a half-edge with this vertex as its tail.
public struct b3HullVertex: Sendable {
    /// A half-edge that has this vertex as the origin
    /// Can be used along with edge twins and winding order
    /// to traverse all the edges connected to this vertex.
    public var edge: UInt8

    @inline(__always)
    public init(edge: UInt8 = 0) {
        self.edge = edge
    }
}

/// Half-edge for hull data structure
public struct b3HullHalfEdge: Sendable {
    /// Next edge index CCW
    public var next: UInt8
    /// Twin edge index
    public var twin: UInt8
    /// index of origin vertex and point
    public var origin: UInt8
    /// Face to the left of this edge
    public var face: UInt8

    @inline(__always)
    public init(next: UInt8 = 0, twin: UInt8 = 0, origin: UInt8 = 0, face: UInt8 = 0) {
        self.next = next
        self.twin = twin
        self.origin = origin
        self.face = face
    }
}

/// A hull face. Hulls use a half-edge data structure, so a face
/// can be determined from a single half-edge index.
public struct b3HullFace: Sendable {
    /// An arbitrary half-edge on this face
    public var edge: UInt8

    @inline(__always)
    public init(edge: UInt8 = 0) {
        self.edge = edge
    }
}

/// 64-bit hull version. Useful for validating serialized data.
public let B3_HULL_VERSION: UInt64 = 0x6B1E_39D4_A87C_25F3

/// A convex hull.
/// @note This data structure has data hanging off the end and cannot be directly copied:
/// use it through `UnsafePointer<b3HullData>`, and its arrays through the `b3GetHull*` accessors.
public struct b3HullData: Sendable {
    /// Version must be first and match B3_HULL_VERSION
    public var version: UInt64
    /// Hash of this hull (this field is zero when the hash is computed).
    public var hash: UInt64
    /// Axis-aligned box in local space.
    public var aabb: b3AABB
    /// Surface area, typically in squared meters.
    public var surfaceArea: Float
    /// Volume, typically in m^3.
    public var volume: Float
    /// The radius of the largest sphere at the center.
    public var innerRadius: Float
    /// The local centroid.
    public var center: b3Vec3
    /// The inertia tensor about the centroid.
    public var centralInertia: b3Matrix3
    /// The vertex count.
    public var vertexCount: Int32
    /// Offset of the vertex array in bytes from the struct address.
    public var vertexOffset: Int32
    /// Offset of the point array in bytes from the struct address.
    public var pointOffset: Int32
    /// This is the half-edge count (double the edge count).
    public var edgeCount: Int32
    /// Offset of the edge array in bytes from the struct address.
    public var edgeOffset: Int32
    /// The face count. Hulls faces are convex polygons.
    public var faceCount: Int32
    /// Offset of the face plane array in bytes from the struct address.
    public var planeOffset: Int32
    /// Offset of the face array in bytes from the struct address.
    public var faceOffset: Int32
    /// Offset of structure of array (SOA) vertices.
    public var soaVertexOffset: Int32
    /// Offset of structure of array (SOA) unit normal vectors.
    public var soaNormalOffset: Int32
    /// Offset of dot(n1, n2) for each full edge.
    public var edgeCosineOffset: Int32
    /// The total number of bytes for this hull.
    public var byteCount: Int32
    /// Explicit padding for determinism.
    public var padding: Int32

    @inline(__always)
    public init(version: UInt64 = 0, hash: UInt64 = 0, aabb: b3AABB = b3AABB(), surfaceArea: Float = 0, volume: Float = 0, innerRadius: Float = 0, center: b3Vec3 = b3Vec3(), centralInertia: b3Matrix3 = b3Matrix3(), vertexCount: Int32 = 0, vertexOffset: Int32 = 0, pointOffset: Int32 = 0, edgeCount: Int32 = 0, edgeOffset: Int32 = 0, faceCount: Int32 = 0, planeOffset: Int32 = 0, faceOffset: Int32 = 0, soaVertexOffset: Int32 = 0, soaNormalOffset: Int32 = 0, edgeCosineOffset: Int32 = 0, byteCount: Int32 = 0, padding: Int32 = 0) {
        self.version = version
        self.hash = hash
        self.aabb = aabb
        self.surfaceArea = surfaceArea
        self.volume = volume
        self.innerRadius = innerRadius
        self.center = center
        self.centralInertia = centralInertia
        self.vertexCount = vertexCount
        self.vertexOffset = vertexOffset
        self.pointOffset = pointOffset
        self.edgeCount = edgeCount
        self.edgeOffset = edgeOffset
        self.faceCount = faceCount
        self.planeOffset = planeOffset
        self.faceOffset = faceOffset
        self.soaVertexOffset = soaVertexOffset
        self.soaNormalOffset = soaNormalOffset
        self.edgeCosineOffset = edgeCosineOffset
        self.byteCount = byteCount
        self.padding = padding
    }
}

/// Efficient box hull
public struct b3BoxHull: Sendable {
    /// The embedded hull. So the offsets index into the arrays that follow.
    public var base: b3HullData
    /// Box vertices.
    public var boxVertices: FixedArray8<b3HullVertex>
    /// Box points.
    public var boxPoints: FixedArray8<b3Vec3>
    /// Box half-edges.
    public var boxEdges: FixedArray24<b3HullHalfEdge>
    /// Box face planes.
    public var boxPlanes: FixedArray6<b3Plane>
    /// Box faces.
    public var boxFaces: FixedArray6<b3HullFace>
    /// Explicit padding.
    public var padding: FixedArray2<UInt8>
    /// vertex x
    public var vx: FixedArray8<Float>
    /// vertex y
    public var vy: FixedArray8<Float>
    /// vertex z
    public var vz: FixedArray8<Float>
    /// normal x, padded to multiple of 8
    public var nx: FixedArray8<Float>
    /// normal y, padded to multiple of 8
    public var ny: FixedArray8<Float>
    /// normal z, padded to multiple of 8
    public var nz: FixedArray8<Float>
    /// dot(n1, n2) for each full edge.
    public var edgeCosines: FixedArray12<Float>

    @inline(__always)
    public init(base: b3HullData = b3HullData(), boxVertices: FixedArray8<b3HullVertex> = FixedArray8(repeating: b3HullVertex()), boxPoints: FixedArray8<b3Vec3> = FixedArray8(repeating: b3Vec3()), boxEdges: FixedArray24<b3HullHalfEdge> = FixedArray24(repeating: b3HullHalfEdge()), boxPlanes: FixedArray6<b3Plane> = FixedArray6(repeating: b3Plane()), boxFaces: FixedArray6<b3HullFace> = FixedArray6(repeating: b3HullFace()), padding: FixedArray2<UInt8> = FixedArray2(repeating: 0), vx: FixedArray8<Float> = FixedArray8(repeating: 0), vy: FixedArray8<Float> = FixedArray8(repeating: 0), vz: FixedArray8<Float> = FixedArray8(repeating: 0), nx: FixedArray8<Float> = FixedArray8(repeating: 0), ny: FixedArray8<Float> = FixedArray8(repeating: 0), nz: FixedArray8<Float> = FixedArray8(repeating: 0), edgeCosines: FixedArray12<Float> = FixedArray12(repeating: 0)) {
        self.base = base
        self.boxVertices = boxVertices
        self.boxPoints = boxPoints
        self.boxEdges = boxEdges
        self.boxPlanes = boxPlanes
        self.boxFaces = boxFaces
        self.padding = padding
        self.vx = vx
        self.vy = vy
        self.vz = vz
        self.nx = nx
        self.ny = ny
        self.nz = nz
        self.edgeCosines = edgeCosines
    }
}

/// Get read only hull vertices.
@inline(__always)
public func b3GetHullVertices(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<b3HullVertex>? {
    if hull.pointee.vertexOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.vertexOffset)).assumingMemoryBound(to: b3HullVertex.self)
}

/// Get read only hull points.
@inline(__always)
public func b3GetHullPoints(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<b3Vec3>? {
    if hull.pointee.pointOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.pointOffset)).assumingMemoryBound(to: b3Vec3.self)
}

/// Get read only hull half edges.
@inline(__always)
public func b3GetHullEdges(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<b3HullHalfEdge>? {
    if hull.pointee.edgeOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.edgeOffset)).assumingMemoryBound(to: b3HullHalfEdge.self)
}

/// Get read only hull planes.
@inline(__always)
public func b3GetHullPlanes(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<b3Plane>? {
    if hull.pointee.planeOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.planeOffset)).assumingMemoryBound(to: b3Plane.self)
}

/// Get read only hull faces.
@inline(__always)
public func b3GetHullFaces(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<b3HullFace>? {
    if hull.pointee.faceOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.faceOffset)).assumingMemoryBound(to: b3HullFace.self)
}

/// Get read only SOA vertices. This is an array of vertices with all x values,
/// y values, and z values as separate arrays. The array lengths are padded to
/// a multiple of 8. The padded values are repeats of the first value.
@inline(__always)
public func b3GetHullSoaVertices(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<Float>? {
    if hull.pointee.soaVertexOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.soaVertexOffset)).assumingMemoryBound(to: Float.self)
}

/// Get read only SOA unit normal vectors. This is an array of normals with all x values,
/// y values, and z values as separate arrays. The array lengths are padded to
/// a multiple of 8. The padded values are 0.
@inline(__always)
public func b3GetHullSoaNormals(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<Float>? {
    if hull.pointee.soaNormalOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.soaNormalOffset)).assumingMemoryBound(to: Float.self)
}

/// Get the dot products of the two adjacent face normals for each full edge.
@inline(__always)
public func b3GetHullEdgeCosines(_ hull: UnsafePointer<b3HullData>) -> UnsafePointer<Float>? {
    if hull.pointee.edgeCosineOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hull).advanced(by: Int(hull.pointee.edgeCosineOffset)).assumingMemoryBound(to: Float.self)
}

// MARK: Shape collision

/// A manifold point is a contact point belonging to a contact manifold.
/// It holds details related to the geometry and dynamics of the contact points.
/// Box3D uses speculative collision so some contact points may be separated.
/// You may use the maxNormalImpulse to determine if there was an interaction during
/// the time step.
public struct b3ManifoldPoint: Sendable {
    /// Location of the contact point relative to the bodyA center of mass in world space.
    public var anchorA: b3Vec3
    /// Location of the contact point relative to the bodyB center of mass in world space.
    public var anchorB: b3Vec3
    /// The separation of the contact point, negative if penetrating
    public var separation: Float
    /// The impulse along the manifold normal vector. Since Box3D uses sub-stepping, this is
    /// result from the final sub-step.
    public var normalImpulse: Float
    /// The total normal impulse applied across sub-stepping and restitution. This is important
    /// to identify speculative contact points that had an interaction in the time step.
    /// This includes the warm starting impulse, the sub-step delta impulse, and the restitution
    /// impulse.
    public var totalNormalImpulse: Float
    /// Relative normal velocity pre-solve. Negative when approaching. This is only
    /// computed if hit events are enabled.
    public var normalVelocity: Float
    /// Cached separation used for contact recycling
    public var baseSeparation: Float
    /// Local point for matching
    /// Uniquely identifies a contact point between two shapes
    public var featureId: UInt32
    /// Triangle index if one of the shapes is a mesh or height field
    public var triangleIndex: Int32
    /// Did this contact point exist in the previous step?
    public var persisted: Bool
    /// b3TriangleFeature
    public var triangleFeature: UInt8
    /// b3MeshContactFlags
    public var meshFlags: UInt8

    @inline(__always)
    public init(anchorA: b3Vec3 = b3Vec3(), anchorB: b3Vec3 = b3Vec3(), separation: Float = 0, normalImpulse: Float = 0, totalNormalImpulse: Float = 0, normalVelocity: Float = 0, baseSeparation: Float = 0, featureId: UInt32 = 0, triangleIndex: Int32 = 0, persisted: Bool = false, triangleFeature: UInt8 = 0, meshFlags: UInt8 = 0) {
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.separation = separation
        self.normalImpulse = normalImpulse
        self.totalNormalImpulse = totalNormalImpulse
        self.normalVelocity = normalVelocity
        self.baseSeparation = baseSeparation
        self.featureId = featureId
        self.triangleIndex = triangleIndex
        self.persisted = persisted
        self.triangleFeature = triangleFeature
        self.meshFlags = meshFlags
    }
}

/// A contact manifold describes the contact points between colliding shapes.
/// @note Box3D uses speculative collision so some contact points may be separated.
public struct b3Manifold: Sendable {
    /// The manifold points. There may be 1 to 4 valid points.
    public var points: FixedArray4<b3ManifoldPoint>
    /// The unit normal vector in world space, points from shape A to shape B
    public var normal: b3Vec3
    /// Central friction angular impulse (applied about the normal). This is the result for the final internal sub-step.
    public var twistImpulse: Float
    /// Central friction linear impulse. This is the result for the final internal sub-step.
    public var frictionImpulse: b3Vec3
    /// Rolling resistance angular impulse. This is the result for the final internal sub-step.
    public var rollingImpulse: b3Vec3
    /// The number of contact points, will be 0 to 4
    public var pointCount: Int32

    @inline(__always)
    public init(points: FixedArray4<b3ManifoldPoint> = FixedArray4(repeating: b3ManifoldPoint()), normal: b3Vec3 = b3Vec3(), twistImpulse: Float = 0, frictionImpulse: b3Vec3 = b3Vec3(), rollingImpulse: b3Vec3 = b3Vec3(), pointCount: Int32 = 0) {
        self.points = points
        self.normal = normal
        self.twistImpulse = twistImpulse
        self.frictionImpulse = frictionImpulse
        self.rollingImpulse = rollingImpulse
        self.pointCount = pointCount
    }
}

/// Cached separating axis feature.
public struct b3SeparatingFeature: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_invalidAxis = b3SeparatingFeature(rawValue: 0)
public let b3_backsideAxis = b3SeparatingFeature(rawValue: 1)
public let b3_faceAxisA = b3SeparatingFeature(rawValue: 2)
public let b3_faceAxisB = b3SeparatingFeature(rawValue: 3)
public let b3_edgePairAxis = b3SeparatingFeature(rawValue: 4)
public let b3_closestPointsAxis = b3SeparatingFeature(rawValue: 5)
/// These are for testing
public let b3_manualFaceAxisA = b3SeparatingFeature(rawValue: 6)
public let b3_manualFaceAxisB = b3SeparatingFeature(rawValue: 7)
public let b3_manualEdgePairAxis = b3SeparatingFeature(rawValue: 8)

/// Cached triangle feature.
public struct b3TriangleFeature: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_featureNone = b3TriangleFeature(rawValue: 0)
public let b3_featureTriangleFace = b3TriangleFeature(rawValue: 1)
public let b3_featureHullFace = b3TriangleFeature(rawValue: 2)
/// v1-v2
public let b3_featureEdge1 = b3TriangleFeature(rawValue: 3)
/// v2-v3
public let b3_featureEdge2 = b3TriangleFeature(rawValue: 4)
/// v3-v1
public let b3_featureEdge3 = b3TriangleFeature(rawValue: 5)
public let b3_featureVertex1 = b3TriangleFeature(rawValue: 6)
public let b3_featureVertex2 = b3TriangleFeature(rawValue: 7)
public let b3_featureVertex3 = b3TriangleFeature(rawValue: 8)

/// This gives debug information about how a contact point was generated.
public struct b3MeshContactFlags: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Normal is a hull face normal.
public let b3_meshContactHullFace = b3MeshContactFlags(rawValue: 0x01)
/// The normal is snapped to the triangle normal.
public let b3_meshContactSnapped = b3MeshContactFlags(rawValue: 0x02)
/// The contact is considered deep (2 * linear slop).
public let b3_meshContactDeep = b3MeshContactFlags(rawValue: 0x04)

/// Separating axis test cache. Provides temporal acceleration of collision routines.
public struct b3SATCache: Sendable {
    /// The separation when the cache is populated. Negative for overlap.
    public var separation: Float
    /// b3SeparatingFeature.
    public var type: UInt8
    /// Index of the feature on shape A.
    public var indexA: UInt8
    /// Index of the feature on shape B.
    public var indexB: UInt8
    /// Was the cache re-used?
    public var hit: UInt8

    @inline(__always)
    public init(separation: Float = 0, type: UInt8 = 0, indexA: UInt8 = 0, indexB: UInt8 = 0, hit: UInt8 = 0) {
        self.separation = separation
        self.type = type
        self.indexA = indexA
        self.indexB = indexB
        self.hit = hit
    }
}

/// Contact points are always the result of two edges intersecting.
/// It can be two edges of the same shape, which is just a shape vertex.
/// Or a contact point can be the result of two edges crossing from different shapes.
/// This is designed to support hull versus hull, but it is adapted to work
/// with all shape types. The feature pair is used to identify contact points
/// for temporal coherence and warm starting.
public struct b3FeaturePair: Sendable {
    /// Incoming type (either edge on shape A or shape B)
    public var owner1: UInt8
    /// Incoming edge index (into associated shape array)
    public var index1: UInt8
    /// Outgoing type (either edge on shape A or shape B)
    public var owner2: UInt8
    /// Outgoing edge index (into associated shape array)
    public var index2: UInt8

    @inline(__always)
    public init(owner1: UInt8 = 0, index1: UInt8 = 0, owner2: UInt8 = 0, index2: UInt8 = 0) {
        self.owner1 = owner1
        self.index1 = index1
        self.owner2 = owner2
        self.index2 = index2
    }
}

/// A local manifold point and normal in frame A.
public struct b3LocalManifoldPoint: Sendable {
    /// Local point in frame A.
    public var point: b3Vec3
    /// The contact point separation. Negative for overlap.
    public var separation: Float
    /// The feature pair for this point.
    public var pair: b3FeaturePair
    /// The triangle index when collide with a mesh or height-field.
    public var triangleIndex: Int32
    /// b3TriangleFeature
    public var triangleFeature: UInt8
    /// b3MeshContactFlags
    public var meshFlags: UInt8

    @inline(__always)
    public init(point: b3Vec3 = b3Vec3(), separation: Float = 0, pair: b3FeaturePair = b3FeaturePair(), triangleIndex: Int32 = 0, triangleFeature: UInt8 = 0, meshFlags: UInt8 = 0) {
        self.point = point
        self.separation = separation
        self.pair = pair
        self.triangleIndex = triangleIndex
        self.triangleFeature = triangleFeature
        self.meshFlags = meshFlags
    }
}

/// A local manifold with no dynamic information. Used by b3Collide functions.
public struct b3LocalManifold {
    /// Local normal in frame A.
    public var normal: b3Vec3
    /// The triangle normal.
    public var triangleNormal: b3Vec3
    /// The manifold points. From a point buffer.
    public var points: UnsafeMutablePointer<b3LocalManifoldPoint>?
    /// The number of manifold points. Only bounded by the buffer capacity.
    public var pointCount: Int32
    /// The index of the triangle.
    public var triangleIndex: Int32
    /// The triangle feature involved.
    public var feature: b3TriangleFeature

    @inline(__always)
    public init(normal: b3Vec3 = b3Vec3(), triangleNormal: b3Vec3 = b3Vec3(), points: UnsafeMutablePointer<b3LocalManifoldPoint>? = nil, pointCount: Int32 = 0, triangleIndex: Int32 = 0, feature: b3TriangleFeature = b3_featureNone) {
        self.normal = normal
        self.triangleNormal = triangleNormal
        self.points = points
        self.pointCount = pointCount
        self.triangleIndex = triangleIndex
        self.feature = feature
    }
}

/// This is used for computing 2D hulls in service of contact manifold simplification.
/// Placed here for testing. Internal.
public struct b3Point2D: Sendable {
    /// 2D point
    public var p: b3Vec2
    /// separation of the associated contact point
    public var separation: Float
    /// original index of the associated contact point
    public var originalIndex: Int32

    @inline(__always)
    public init(p: b3Vec2 = b3Vec2(), separation: Float = 0, originalIndex: Int32 = 0) {
        self.p = p
        self.separation = separation
        self.originalIndex = originalIndex
    }
}

/// Options for how a 2D hull is built.
public struct b3Hull2DFlags: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Keep collinear points.
public let b3_hull2DKeepCollinear = b3Hull2DFlags(rawValue: 0x01)
/// Only merge identical points.
public let b3_hull2DExactMerge = b3Hull2DFlags(rawValue: 0x02)
/// Order the output points by the input order.
public let b3_hull2DIndexOrder = b3Hull2DFlags(rawValue: 0x04)

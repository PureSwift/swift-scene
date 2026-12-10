// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/arena_allocator.h (the arena part), src/contact.h's caches, src/shape.h's b3Shape and
// src/mesh_contact.c's b3Cluster and b3NeighborResult, copied unchanged, for the tests. libbox3d
// exports b3CreateArena, b3DestroyArena and b3ArenaOverflowAlloc. And b3x_<name> wrappers of
// mesh_contact.c's static functions and shape.h's static inline ones, which wrapper_mesh_contact.c
// copies.

#pragma once

#include "math_internal.h"

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// MARK: arena_allocator.h

// Heap-allocated fallback block tracked when an arena bump overflows.
typedef struct b3OverflowBlock
{
	char* data;
	int size;
} b3OverflowBlock;

// b3DeclareArray( b3OverflowBlock ), expanded
typedef struct b3DynamicArray_b3OverflowBlock
{
	struct b3OverflowBlock* data;
	int count;
	int capacity;
} b3DynamicArray_b3OverflowBlock;

// Shared, heap-allocated state co-owned by every copy of a b3Arena.
typedef struct b3ArenaSharedState
{
	b3DynamicArray_b3OverflowBlock overflows;
	int maxIndex;	   // high water mark of the bump pointer this step
	int overflowBytes; // total bytes in overflow blocks this step
	int peakDemand;	   // all-time peak of (maxIndex + overflowBytes), survives sync
} b3ArenaSharedState;

typedef struct b3Arena
{
	char* memory;
	int capacity;
	int index;
	b3ArenaSharedState* shared;
} b3Arena;

// 16-byte alignment for SSE2 + typical struct alignment.
#define B3_ARENA_ALIGNMENT 16

b3Arena b3CreateArena( int capacity );
void b3DestroyArena( b3Arena* arena );
void* b3ArenaOverflowAlloc( b3Arena* arena, int size );
void b3ArenaSync( b3Arena* arena );

static inline void* b3Bump( b3Arena* arena, int size )
{
	if ( size == 0 )
	{
		return NULL;
	}

	int aligned = ( arena->index + ( B3_ARENA_ALIGNMENT - 1 ) ) & ~( B3_ARENA_ALIGNMENT - 1 );

	if ( aligned + size > arena->capacity )
	{
		return b3ArenaOverflowAlloc( arena, size );
	}

	arena->index = aligned + size;
	if ( arena->index > arena->shared->maxIndex )
	{
		arena->shared->maxIndex = arena->index;
	}
	return arena->memory + aligned;
}

// MARK: contact.h

typedef union b3ContactCache
{
	b3SATCache satCache;
	b3SimplexCache simplexCache;
} b3ContactCache;

typedef struct b3TriangleCache
{
	int triangleIndex;
	b3ContactCache cache;
} b3TriangleCache;

// MARK: shape.h

typedef struct b3Shape
{
	int id;
	int bodyId;
	int prevShapeId;
	int nextShapeId;
	int sensorIndex;
	int proxyKey;
	b3ShapeType type;
	float density;
	float explosionScale;
	float aabbMargin;

	b3AABB aabb;
	b3Vec3 localCentroid;

	int materialCount;
	b3SurfaceMaterial material;
	b3SurfaceMaterial* materials;

	b3Filter filter;
	void* userData;
	void* userShape;

	uint32_t nameId;
	uint16_t generation;

	// b3ShapeFlags
	uint8_t flags;

	union
	{
		b3Capsule capsule;
		b3Sphere sphere;
		const b3HullData* hull;
		b3Mesh mesh;
		const b3HeightFieldData* heightField;
		const b3CompoundData* compound;
	};

} b3Shape;

// The byte offset of b3Shape's field `field`, in declaration order (the union is 23), or -1.
int b3x_ShapeFieldOffset( int field );

// shape.h's static inline functions.
b3Triangle b3x_GetMeshTriangle( const b3Mesh* mesh, int triangleIndex );
bool b3x_GetNeighborNormal( const b3Shape* shape, int triangleIndex, int edgeIndex, b3Vec3* normal );
bool b3x_IsConvexVertex( const b3Shape* shape, int triangleIndex, int vertexIndex );
bool b3x_ShouldShapesCollide( b3Filter filterA, b3Filter filterB );
bool b3x_IsConvex( b3ShapeType type );

// MARK: mesh_contact.c

typedef struct b3Cluster
{
	b3Vec3 manifoldNormal;
	b3Vec3 triangleNormal;
	b3LocalManifoldPoint* points;
	int pointCapacity;
	int pointCount;
} b3Cluster;

typedef enum b3NeighborResult
{
	// Admit for flat edges.
	b3_neighborAdmit,
	// Skip for convex edges.
	b3_neighborSkip,
	// Snap for concave edges.
	b3_neighborSnap,
	// Drop for a cliff.
	b3_neighborDrop,
} b3NeighborResult;

int b3x_CullPoints( b3Point2D* points, int count, bool sweep );
int b3x_DropInteriorPoints( b3Point2D* points, int count, float margin );
void b3x_KeepDeepestPoint( b3Point2D* kept, int keptCount, const b3LocalManifoldPoint* points, int count, b3Vec3 origin, b3Vec3 u,
						   b3Vec3 v );
// Runs on its own arena of `arenaCapacity` bytes, so a small one exercises the overflow path.
int b3x_ReduceCluster( b3LocalManifoldPoint* points, int count1, b3Vec3 normal, int arenaCapacity );
bool b3x_GetNeighborTangent( const b3Shape* shape, int triangleIndex, const b3Vec3* vertices, b3Matrix3 meshToLocal,
							 int edgeIndex, b3Vec3* tangent );
bool b3x_IsInVertexRegion( const b3Vec3* vertices, int vertexIndex, b3Vec3 normal );
bool b3x_IsInVertexCone( const b3Shape* shape, int triangleIndex, int vertexIndex, b3Matrix3 meshToLocal, b3Vec3 normal );
bool b3x_AdmitsVertexNormal( const b3Shape* shape, int triangleIndex, const b3Vec3* vertices, int vertexIndex,
							 b3Matrix3 meshToLocal, b3Vec3 normal );
b3NeighborResult b3x_TestNeighbors( const b3Shape* shape, int triangleIndex, const b3Vec3* vertices, b3Matrix3 meshToLocal,
									b3TriangleFeature feature, b3Vec3 candidateNormal, int* ownerEdge );
bool b3x_ClassifyHullFacePoint( const b3Vec3* vertices, b3Vec3 triangleNormal, b3Vec3 point, b3FeaturePair pair,
								int* vertexMask, int* edgeMask );
b3NeighborResult b3x_TestHullFaceNeighbors( const b3Shape* shape, int triangleIndex, const b3Vec3* vertices,
											b3Matrix3 meshToLocal, const b3LocalManifold* manifold,
											b3TriangleFeature* nearFeature );
void b3x_CollideBoundaryEdge( b3LocalManifold* manifold, const b3Shape* shapeA, int triangleIndex, const b3Vec3* vertices,
							  b3Matrix3 meshToLocal, const b3HullData* hull, float speculativeDistance );

// b3CollideMeshTriangles with a NULL task context. The clusters and their points are in the arena.
int b3x_CollideMeshTriangles( b3Cluster** clustersOut, const b3Shape* shapeA, const b3Shape* shapeB, b3Transform transformAtoB,
							  b3TriangleCache* triangleCaches, int triangleCount, bool enableSpeculative, bool handleGhosts,
							  bool isFast, int manifoldCapacity, b3Arena* arena );

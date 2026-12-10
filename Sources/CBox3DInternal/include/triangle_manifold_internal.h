// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/triangle_manifold.c: its b3TriangleData type, copied unchanged, and b3x_<name>
// wrappers of its static functions, which wrapper_triangle_manifold.c copies. Also a b3x_
// wrapper of hull.c's b3CollideMoverAndHull, which src/shape.h declares.

#pragma once

#include "manifold_internal.h"

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>

typedef struct b3TriangleData
{
	b3Vec3 v1, v2, v3;
	b3Vec3 e1, e2, e3;
	b3Plane plane;
} b3TriangleData;

b3TriangleFeature b3x_GetTriangleFeature( const b3SimplexCache* cache );
bool b3x_ClipSegmentToTriangleFace( b3ClipVertex segment[2], const b3Vec3* points, b3Plane plane );
b3SeparatingAxis b3x_QueryTriangleFaceAndCapsule( b3Plane plane, const b3Capsule* capsule );
b3SeparatingAxis b3x_QueryTriangleAndCapsuleEdges( const b3Vec3* vertices, b3Plane plane, const b3Capsule* capsule );
void b3x_BuildTriangleAndCapsuleEdgeContact( b3LocalManifold* manifold, const b3Vec3* triangle, b3Plane plane,
											 const b3Capsule* capsule, b3SeparatingAxis query );
int b3x_GetTriangleSupport( b3Vec3* points, b3Vec3 direction );
b3SeparatingAxis b3x_QueryTriangleFace( const b3TriangleData* triangle, const b3HullData* hull );
b3SeparatingAxis b3x_QueryHullFace( const b3TriangleData* triangle, const b3HullData* hull );
b3SeparatingAxis b3x_QueryTriangleAndHullEdges( const b3TriangleData* triangle, const b3HullData* hull );
float b3x_CollideHullFace( b3LocalManifold* manifold, int pointCapacity, const b3TriangleData* triangle, const b3HullData* hull,
						   b3SeparatingAxis query, b3SATCache* cache, bool enableSpeculative );
float b3x_CollideTriangleFace( b3LocalManifold* manifold, int pointCapacity, const b3TriangleData* triangle,
							   const b3HullData* hull, b3SeparatingAxis query, b3SATCache* cache, bool enableSpeculative );
void b3x_CollideTriangleAndHullEdges( b3LocalManifold* manifold, int capacity, b3Vec3 trianglePoint, b3Vec3 triangleEdge,
									  const b3HullData* hull, b3SeparatingAxis query, b3SATCache* cache );

int b3x_CollideMoverAndHull( b3PlaneResult* result, const b3HullData* shape, const b3Capsule* mover );

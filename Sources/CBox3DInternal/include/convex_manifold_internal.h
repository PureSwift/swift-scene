// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// b3x_ wrappers of the static functions of Box3D's src/convex_manifold.c and
// src/convex_manifold_wide.inl (4 wide), which wrapper_convex_manifold.c copies.

#pragma once

#include "manifold_internal.h"

#include <stdbool.h>

// convex_manifold.c
int b3x_ClipSegment( b3ClipVertex segment[2], b3Plane plane );
int b3x_ClipSegmentToHullFace( b3ClipVertex segment[2], const b3HullData* hull, int refFace );
b3SeparatingAxis b3x_QueryFaceDirectionHullAndCapsule( const b3HullData* hull, const b3Capsule* capsule, b3Transform capsuleTransform );
b3SeparatingAxis b3x_QueryEdgeDirectionHullAndCapsule( const b3HullData* hull, const b3Capsule* capsule, b3Transform capsuleTransform );
bool b3x_BuildHullFaceAndCapsuleContact( b3LocalManifold* manifold, const b3HullData* hullA, const b3Capsule* capsuleB,
										 b3Transform transformBtoA, b3SeparatingAxis query );
bool b3x_BuildHullAndCapsuleEdgeContact( b3LocalManifold* manifold, int capacity, const b3HullData* hullA, const b3Capsule* capsuleB,
										 b3Transform transformBtoA, b3SeparatingAxis query );
void b3x_ReduceManifoldPoints( b3LocalManifold* manifold, int capacity, b3LocalManifoldPoint* points, int count );
int b3x_BuildPolygon( b3ClipVertex* out, b3Transform transform, const b3HullData* hull, int incFace, b3Plane refPlane );
bool b3x_BuildFaceAContact( b3LocalManifold* manifold, int capacity, const b3HullData* hullA, const b3HullData* hullB,
							b3Transform transformBtoA, b3SeparatingAxis query, b3SATCache* cache );
bool b3x_BuildFaceBContact( b3LocalManifold* manifold, int capacity, const b3HullData* hullA, const b3HullData* hullB,
							b3Transform transformBtoA, b3SeparatingAxis query, b3SATCache* cache );
bool b3x_BuildEdgeContact( b3LocalManifold* manifold, const b3HullData* hullA, const b3HullData* hullB, b3Transform transformBtoA,
						   b3SeparatingAxis query, b3SATCache* cache );

// convex_manifold_wide.inl, 4 wide
int b3x_RoundUpToSIMDWidth( int count );
void b3x_NegativeTransformFromSoA( b3Matrix3 R, b3Vec3 p, const float* inX, const float* inY, const float* inZ, int n, float* outX,
								   float* outY, float* outZ, bool isPoint );
void b3x_GetSupportWide( b3Vec3 normal, const float* vx, const float* vy, const float* vz, int n, float bias, float* support,
						 int* vertexIndex );
float b3x_GetFaceSeparation( b3Vec3 direction, float planeSeparation, const float* vx, const float* vy, const float* vz, int n,
							 b3Vec3 center, b3Vec3 extents, int* vertexIndex );
void b3x_GetFaceDots( const b3HullData* hull, b3Vec3 d, float* dots );
int b3x_TestEdgeCandidateSorted( float a1, float a2, float c, float bound );
void b3x_GetFacePlaneSeparations( const b3HullData* hull, b3Vec3 otherCenter, float* separations );
int b3x_FilterEdgeCandidates( const b3HullData* hull, const float* planeSeparations, float bound, int* edgeIndices, int count );

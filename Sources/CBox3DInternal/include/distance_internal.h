// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/distance.c: its types, copied unchanged, and b3x_<name> wrappers of its static
// functions, which wrapper_distance.c copies.

#pragma once

#include "math_internal.h"

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

typedef enum b3SeparationType
{
	b3_separationUnknown = 0,
	b3_separationVertices,
	b3_separationEdges,
	b3_separationFaceA,
	b3_separationFaceB,
} b3SeparationType;

typedef struct b3SeparationFunction
{
	const b3ShapeProxy* proxyA;
	const b3ShapeProxy* proxyB;
	b3Sweep sweepA;
	b3Sweep sweepB;

	// These are associated with different bodies depending on the separation function type.
	// It could be two local vectors/points on the same body (for example, both on bodyA).
	b3Vec3 witness1;
	b3Vec3 witness2;

	b3SeparationType type;
} b3SeparationFunction;

void b3x_BarycentricCoordsEdge( float out[3], b3Vec3 a, b3Vec3 b );
void b3x_BarycentricCoordsTri( float out[4], b3Vec3 a, b3Vec3 b, b3Vec3 c );
void b3x_BarycentricCoordsTet( float out[5], b3Vec3 a, b3Vec3 b, b3Vec3 c, b3Vec3 d );
float b3x_GetMetric( const b3Simplex* simplex );
void b3x_WriteCache( b3SimplexCache* cache, const b3Simplex* simplex );
bool b3x_SolveSimplex2( b3Simplex* simplex );
bool b3x_SolveSimplex3( b3Simplex* simplex );
bool b3x_SolveSimplex4( b3Simplex* simplex );
void b3x_ComputeWitnessPoints( const b3Simplex* simplex, b3Vec3* vertexA, b3Vec3* vertexB );
b3Transform b3x_GetFinalSweepTransform( const b3Sweep* sweep );
int b3x_UniqueCount( int vertexCount, int vertices[3] );
bool b3x_CheckFastEdges( b3Transform xfA, b3Vec3 localEdgeA, b3Transform xfB, b3Vec3 localEdgeB, b3Vec3 axis0 );
b3SeparationFunction b3x_MakeSeparationFunction( const b3SimplexCache* cache, const b3ShapeProxy* proxyA, const b3Sweep* sweepA,
												  const b3ShapeProxy* proxyB, const b3Sweep* sweepB, b3Vec3 worldNormal, float t1 );
float b3x_FindMinSeparation( b3SeparationFunction* fcn, int* indexA, int* indexB, float t );
float b3x_EvaluateSeparation( b3SeparationFunction* fcn, int index1, int index2, float beta );
void b3x_ForceFixedAxis( b3SeparationFunction* fcn, float beta );

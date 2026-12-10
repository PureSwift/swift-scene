// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The functions of Box3D's height_field.c that its static library has but its installed headers don't
// declare (from shape.h), mesh.c's b3QuantizeEdgeAngle, which height_field.c calls, and b3x_ wrappers of
// shape.h's static inline b3GetHeightFieldTriangleCount and height_field.c's static b3GetHeightFieldCellCorners.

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
#include <stdint.h>

// shape.h
int b3CollideMoverAndHeightField( b3PlaneResult* results, int capacity, const b3HeightFieldData* shape, const b3Capsule* mover );
b3Triangle b3GetHeightFieldTriangle( const b3HeightFieldData* heightField, int triangleIndex );
int b3GetHeightFieldMaterial( const b3HeightFieldData* heightField, int triangleIndex );
bool b3GetHeightFieldNeighborNormal( const b3HeightFieldData* heightField, int triangleIndex, int edgeIndex, b3Vec3* normal );
bool b3IsHeightFieldVertexConvex( const b3HeightFieldData* heightField, int triangleIndex, int vertexIndex );
int b3GetHeightFieldVertexTriangles( const b3HeightFieldData* heightField, int vertex, int triangles[6] );
int8_t b3QuantizeEdgeAngle( float radians );
int b3x_GetHeightFieldTriangleCount( const b3HeightFieldData* heightField );

// height_field.c
void b3x_GetHeightFieldCellCorners( const b3HeightFieldData* hf, int row, int column, b3Vec3 corners[4] );

// The byte offsets of b3HeightFieldData's fields and its size, as C lays them out.
int b3x_HeightFieldDataOffset( int field );

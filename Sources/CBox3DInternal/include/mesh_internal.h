// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// The mesh.c functions Box3D's internal shape.h declares, for the tests: libbox3d exports them,
// none is static. And b3x_ copies of mesh.c's static helpers and a verstable instantiation, from
// wrapper_mesh.c.

#pragma once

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

// shape.h
int b3CollideMoverAndMesh( b3PlaneResult* planes, int capacity, const b3Mesh* shape, const b3Capsule* mover );
bool b3GetMeshNeighborNormal( const b3Mesh* mesh, int triangleIndex, int edgeIndex, b3Vec3* normal );
int b3GetMeshVertexFlag( const b3Mesh* mesh, int triangleIndex, int vertexIndex );
bool b3IsInMeshVertexRing( const b3Mesh* mesh, int triangleIndex, int vertexIndex, b3Vec3 normal, float tolerance );
int8_t b3QuantizeEdgeAngle( float radians );
bool b3IsValidMesh( const b3MeshData* meshData );

// mesh.c's static helpers.
b3CosSin b3x_GetQuantizedCosSin( int code );
b3Vec3 b3x_DecodeRingDirection( uint16_t code );

// The byte offset of b3MeshNode's union, as C lays it out.
int b3x_MeshNodeDataOffset( void );

// A verstable map of uint64_t keys to int values with vt_hash_integer, as mesh.c's b3VertexMap. Runs
// `count` operations: kind 0 inserts (keys[i], vals[i]), 1 gets or inserts, 2 erases keys[i], 3 gets
// keys[i], 4 reserves keys[i] keys, 5 shrinks. results[i] is the value found or inserted (-1 for an
// end iterator) or the erase result. Then writes the keys and values in iteration order, up to
// capacity, and returns the key count. bucketCount gets the bucket count, allocSize the allocation size.
int b3x_VertexMapRun( const int* kinds, const uint64_t* keys, const int* vals, int count, int* results,
					  uint64_t* outKeys, int* outVals, int capacity, size_t* bucketCount, size_t* allocSize );

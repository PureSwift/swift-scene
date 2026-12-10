// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// shape.c's world functions, for the tests: copies of its static helpers (b3ComputeShapeMargin,
// b3UpdateShapeAABBs, b3IsValidMaterial, b3IsValidSphere, b3IsValidCapsule) as b3x_ wrappers over
// b3x_Shape, a wrapper of the exported b3GetShapeUserMaterialId, and accessors of a C world's shapes,
// sensors and body sims, read through b3_worlds. Defined in wrapper_world_shape.c.

#pragma once

#include "compound_internal.h"

#include <stdbool.h>
#include <stdint.h>

float b3x_ComputeShapeMargin( b3x_Shape* shape );
// proxyType is a b3BodyType: taken as an int so Swift files the enum under CBox3D alone.
void b3x_UpdateShapeAABBs( b3x_Shape* shape, b3AABB* fatAABB, b3WorldTransform transform, int proxyType );
bool b3x_IsValidMaterial( const b3SurfaceMaterial* material );
bool b3x_IsValidSphere( const b3Sphere* sphere );
bool b3x_IsValidCapsule( const b3Capsule* capsule );
uint64_t b3x_GetShapeUserMaterialId( const b3x_Shape* shape, int childIndex, int triangleIndex );

// A C world's internals, by world index (b3WorldId.index1 - 1). The shapes come back as the
// b3x_Shape layout, which is the library's b3Shape.
const b3x_Shape* b3x_WorldShapes( int worldIndex, int* count );
const b3AABB* b3x_WorldFatAABBs( int worldIndex, int* count );
int b3x_WorldCompoundShapeCount( int worldIndex );
int b3x_WorldSensorCount( int worldIndex );
int b3x_WorldSensorShapeId( int worldIndex, int sensorIndex );
int b3x_WorldSensorEndEventCount( int worldIndex, int arrayIndex );
int b3x_WorldEndEventArrayIndex( int worldIndex );
int b3x_WorldShapeFreeCount( int worldIndex );
int b3x_WorldBodyHeadShapeId( int worldIndex, int bodyIndex );
int b3x_WorldBodyShapeCount( int worldIndex, int bodyIndex );
uint32_t b3x_WorldBodyFlags( int worldIndex, int bodyIndex );
int b3x_WorldBodySetIndex( int worldIndex, int bodyIndex );
void b3x_WorldBodyForce( int worldIndex, int bodyIndex, b3Vec3* force, b3Vec3* torque );

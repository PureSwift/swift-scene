// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// The functions of Box3D's hull.c that its static library has but its installed headers don't
// declare (from hull.h and shape.h), and b3x_ wrappers of hull.h's static inline functions.

#pragma once

#include "math_internal.h"

#include <box3d/collision.h>

#include <stdbool.h>
#include <stdint.h>

// hull.h
uint64_t b3HashHullData( const b3HullData* hull );
bool b3CompareHullData( const b3HullData* hull1, const b3HullData* hull2 );
int b3x_GetHullSoaStride( int count );

// shape.h
int b3FindHullSupportVertex( const b3HullData* hull, b3Vec3 direction );
int b3FindHullSupportFace( const b3HullData* hull, b3Vec3 direction );
bool b3IsValidHull( const b3HullData* hull );
b3AABB b3ComputeSweptHullAABB( const b3HullData* shape, b3Transform xf1, b3Transform xf2 );
b3ShapeExtent b3ComputeHullExtent( const b3HullData* hull, b3Vec3 origin );
float b3ComputeHullProjectedArea( const b3HullData* hull, b3Vec3 direction );

// The byte offsets of b3BoxHull's arrays, as C lays them out.
int b3x_BoxHullOffset( int field );

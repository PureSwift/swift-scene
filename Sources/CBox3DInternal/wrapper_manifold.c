// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// b3x_ wrappers of manifold.h's static inline functions, and a copy of
// manifold.c's b3ValidatePolygon, compiled with floating-point contraction
// off as Box3D is.

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "manifold_internal.h"

uint32_t b3x_MakeFeatureId( b3FeaturePair pair )
{
	return b3MakeFeatureId( pair );
}

b3SeparatingAxis b3x_GetBestAxis( const b3AxisQuery* query )
{
	return b3GetBestAxis( query );
}

bool b3x_ValidatePolygon( b3ClipVertex* polygon, int count )
{
	// Empty polygons are valid (we can clip away all points when re-constructing manifolds from cache)
	if ( count == 0 )
	{
		return true;
	}

	// Validate that incoming and outgoing edges match
	b3ClipVertex vertex1 = polygon[count - 1];
	for ( int i = 0; i < count; ++i )
	{
		b3ClipVertex vertex2 = polygon[i];

		if ( vertex1.pair.owner2 != vertex2.pair.owner1 )
		{
			return false;
		}

		if ( vertex1.pair.index2 != vertex2.pair.index1 )
		{
			return false;
		}

		vertex1 = vertex2;
	}

	return true;
}
